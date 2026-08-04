#!/usr/bin/env python3
"""Generate, never update in Android tests, the pinned Phase 3 CPU golden."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path

import numpy as np
import onnxruntime as ort
import PIL
from PIL import Image

DETECTOR_SIZE = 640
FEATURE_SIZE = 384
CONFIDENCE_THRESHOLD = 0.368
IOU_THRESHOLD = 0.7
HEAD_PADDING_RATIO = 0.1
FEATURE_MEAN = np.asarray([0.48145466, 0.4578275, 0.40821073], dtype=np.float32)
FEATURE_STD = np.asarray([0.26862954, 0.26130258, 0.27577711], dtype=np.float32)
CCIP_THRESHOLD = 0.17847511429108218
OPTICS_MINIMUM_SAMPLES = 5


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def detector_tensor(image: Image.Image) -> tuple[np.ndarray, dict[str, float | int]]:
    width, height = image.size
    scale = min(DETECTOR_SIZE / width, DETECTOR_SIZE / height)
    scaled_width = round(width * scale)
    scaled_height = round(height * scale)
    pad_x = (DETECTOR_SIZE - scaled_width) // 2
    pad_y = (DETECTOR_SIZE - scaled_height) // 2
    canvas = Image.new("RGB", (DETECTOR_SIZE, DETECTOR_SIZE), (114, 114, 114))
    resized = image.resize((scaled_width, scaled_height), Image.Resampling.BILINEAR)
    canvas.paste(resized, (pad_x, pad_y))
    tensor = np.asarray(canvas, dtype=np.float32).transpose(2, 0, 1)[None, ...] / 255.0
    return tensor, {
        "scale": scale,
        "padX": pad_x,
        "padY": pad_y,
        "originalWidth": width,
        "originalHeight": height,
    }


def iou(lhs: dict[str, float], rhs: dict[str, float]) -> float:
    width = max(0.0, min(lhs["maxX"], rhs["maxX"]) - max(lhs["minX"], rhs["minX"]))
    height = max(0.0, min(lhs["maxY"], rhs["maxY"]) - max(lhs["minY"], rhs["minY"]))
    intersection = width * height
    lhs_area = (lhs["maxX"] - lhs["minX"]) * (lhs["maxY"] - lhs["minY"])
    rhs_area = (rhs["maxX"] - rhs["minX"]) * (rhs["maxY"] - rhs["minY"])
    union = lhs_area + rhs_area - intersection
    return intersection / union if union > 0 else 0.0


def decode_detections(output: np.ndarray, transform: dict[str, float | int]) -> list[dict[str, float]]:
    values = output[0]
    if values.shape[0] == 5:
        values = values.transpose(1, 0)
    if values.shape[1] != 5:
        raise ValueError(f"Unexpected detector output shape: {output.shape}")
    candidates: list[dict[str, float]] = []
    for center_x, center_y, width, height, confidence in values:
        if float(confidence) < CONFIDENCE_THRESHOLD or width <= 0 or height <= 0:
            continue
        scale = float(transform["scale"])
        source_center_x = (float(center_x) - float(transform["padX"])) / scale
        source_center_y = (float(center_y) - float(transform["padY"])) / scale
        source_width = float(width) / scale
        source_height = float(height) / scale
        candidates.append({
            "minX": source_center_x - source_width / 2,
            "minY": source_center_y - source_height / 2,
            "maxX": source_center_x + source_width / 2,
            "maxY": source_center_y + source_height / 2,
            "confidence": float(confidence),
        })
    selected: list[dict[str, float]] = []
    for candidate in sorted(candidates, key=lambda item: item["confidence"], reverse=True):
        if all(iou(candidate, previous) <= IOU_THRESHOLD for previous in selected):
            selected.append(candidate)

    image_width = float(transform["originalWidth"])
    image_height = float(transform["originalHeight"])
    normalized: list[dict[str, float]] = []
    for candidate in selected:
        min_x = max(0.0, candidate["minX"] / image_width)
        min_y = max(0.0, candidate["minY"] / image_height)
        max_x = min(1.0, candidate["maxX"] / image_width)
        max_y = min(1.0, candidate["maxY"] / image_height)
        if max_x <= min_x or max_y <= min_y:
            continue
        width = max_x - min_x
        height = max_y - min_y
        normalized.append({
            "minX": max(0.0, min_x - width * HEAD_PADDING_RATIO),
            "minY": max(0.0, min_y - height * HEAD_PADDING_RATIO),
            "maxX": min(1.0, max_x + width * HEAD_PADDING_RATIO),
            "maxY": min(1.0, max_y + height * HEAD_PADDING_RATIO),
            "confidence": candidate["confidence"],
        })
    return normalized


def feature_tensor(image: Image.Image, detection: dict[str, float]) -> np.ndarray:
    width, height = image.size
    left = max(0, min(width, math.floor(detection["minX"] * width)))
    top = max(0, min(height, math.floor(detection["minY"] * height)))
    right = max(0, min(width, math.ceil(detection["maxX"] * width)))
    bottom = max(0, min(height, math.ceil(detection["maxY"] * height)))
    if right <= left or bottom <= top:
        raise ValueError("Detection produced an empty crop")
    crop = image.crop((left, top, right, bottom)).resize(
        (FEATURE_SIZE, FEATURE_SIZE),
        Image.Resampling.BILINEAR,
    )
    values = np.asarray(crop, dtype=np.float32) / 255.0
    values = (values - FEATURE_MEAN) / FEATURE_STD
    return values.transpose(2, 0, 1)[None, ...]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repository-root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    arguments = parser.parse_args()
    root = arguments.repository_root.resolve()
    contract = json.loads((root / "android/phase0/model-contract.json").read_text(encoding="utf-8"))
    models = {model["runtimeName"]: model for model in contract["models"]}
    detector = models["DETECTOR"]
    feature = models["FEATURE"]
    metrics = models["METRICS"]
    model_root = root / contract["modelRoot"]
    fixture = root / "android/core/ml/src/androidTest/assets/fixtures/anime_three_heads.png"
    image = Image.open(fixture).convert("RGB")

    session_options = ort.SessionOptions()
    # Keep the reference aligned with Android. ORT 1.26 ALL optimization applies
    # an invalid SimplifiedLayerNorm fusion to the pinned FP16 feature graph.
    session_options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_BASIC
    detector_session = ort.InferenceSession(
        str(model_root / detector["file"]),
        sess_options=session_options,
        providers=["CPUExecutionProvider"],
    )
    feature_session = ort.InferenceSession(
        str(model_root / feature["file"]),
        sess_options=session_options,
        providers=["CPUExecutionProvider"],
    )
    metrics_session = ort.InferenceSession(
        str(model_root / metrics["file"]),
        sess_options=session_options,
        providers=["CPUExecutionProvider"],
    )

    detector_input, transform = detector_tensor(image)
    detector_output = detector_session.run(
        [detector["outputs"][0]["name"]],
        {detector["inputs"][0]["name"]: detector_input},
    )[0]
    detections = decode_detections(detector_output, transform)
    if len(detections) < 2:
        raise RuntimeError(f"Fixture must detect at least two heads, found {len(detections)}")
    embeddings = [
        feature_session.run(
            [feature["outputs"][0]["name"]],
            {feature["inputs"][0]["name"]: feature_tensor(image, detection)},
        )[0][0]
        for detection in detections
    ]
    embedding_batch = np.stack(embeddings).astype(np.float32)
    distances = metrics_session.run(
        [metrics["outputs"][0]["name"]],
        {metrics["inputs"][0]["name"]: embedding_batch},
    )[0]

    payload = {
        "schemaVersion": 1,
        "generator": {
            "onnxruntime": ort.__version__,
            "numpy": np.__version__,
            "pillow": PIL.__version__,
            "provider": "CPUExecutionProvider",
        },
        "fixture": {
            "file": str(fixture.relative_to(root)),
            "sha256": sha256(fixture),
        },
        "models": {
            model["file"]: sha256(model_root / model["file"])
            for model in contract["models"]
        },
        "detections": [
            {
                **detection,
                "embedding": embedding.astype(float).tolist(),
            }
            for detection, embedding in zip(detections, embeddings, strict=True)
        ],
        "pairwiseDistances": distances.astype(float).tolist(),
        "ccipThresholdDecisions": (distances <= CCIP_THRESHOLD).tolist(),
        "clusterMembership": [[index] for index in range(len(detections))],
        "clusterMembershipReason": (
            f"Detection count is below OPTICS minimumSamples={OPTICS_MINIMUM_SAMPLES}; "
            "each noise point becomes a singleton."
        ),
    }
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
