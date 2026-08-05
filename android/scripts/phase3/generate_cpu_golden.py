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
BILINEAR_CONTRACT = "animekit-half-pixel-bilinear-v1"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def round_positive_half_up(value: float) -> int:
    """Match Kotlin Float.roundToInt() for the positive image dimensions used here."""
    if value < 0:
        raise ValueError("Image dimensions must not be negative")
    return math.floor(value + 0.5)


def resize_bilinear(
    image: np.ndarray,
    source: tuple[int, int, int, int],
    output_size: tuple[int, int],
) -> np.ndarray:
    """Match ImagePreprocessor's float, half-pixel bilinear sampling without quantization."""
    left, top, right, bottom = source
    output_width, output_height = output_size
    source_width = right - left
    source_height = bottom - top
    if source_width <= 0 or source_height <= 0 or output_width <= 0 or output_height <= 0:
        raise ValueError("Bilinear resize dimensions must be positive")

    output_x = np.arange(output_width, dtype=np.float32)
    output_y = np.arange(output_height, dtype=np.float32)
    source_x = left + ((output_x + np.float32(0.5)) * source_width / output_width - np.float32(0.5))
    source_y = top + ((output_y + np.float32(0.5)) * source_height / output_height - np.float32(0.5))
    source_x = np.clip(source_x, left, right - 1)
    source_y = np.clip(source_y, top, bottom - 1)
    x0 = np.floor(source_x).astype(np.int32)
    y0 = np.floor(source_y).astype(np.int32)
    x1 = np.minimum(x0 + 1, right - 1)
    y1 = np.minimum(y0 + 1, bottom - 1)
    x_weight = (source_x - x0).astype(np.float32)[None, :, None]
    y_weight = (source_y - y0).astype(np.float32)[:, None, None]

    top_values = (
        image[y0[:, None], x0[None, :]].astype(np.float32) * (np.float32(1.0) - x_weight)
        + image[y0[:, None], x1[None, :]].astype(np.float32) * x_weight
    )
    bottom_values = (
        image[y1[:, None], x0[None, :]].astype(np.float32) * (np.float32(1.0) - x_weight)
        + image[y1[:, None], x1[None, :]].astype(np.float32) * x_weight
    )
    return top_values * (np.float32(1.0) - y_weight) + bottom_values * y_weight


def verify_bilinear_contract() -> None:
    source = np.asarray([[[0, 0, 0], [255, 255, 255]]], dtype=np.uint8)
    resized = resize_bilinear(source, (0, 0, 2, 1), (4, 1))[0, :, 0] / np.float32(255.0)
    np.testing.assert_array_equal(
        resized,
        np.asarray([0.0, 0.25, 0.75, 1.0], dtype=np.float32),
    )
    # 1280x721 letterboxed to 640 produces a 360.5px height. Kotlin rounds it to 361,
    # unlike Python's built-in ties-to-even round(), which would silently produce 360.
    assert round_positive_half_up(721 * (640 / 1280)) == 361


def detector_tensor(image: np.ndarray) -> tuple[np.ndarray, dict[str, float | int]]:
    height, width, _ = image.shape
    scale = min(
        np.float32(DETECTOR_SIZE) / np.float32(width),
        np.float32(DETECTOR_SIZE) / np.float32(height),
    )
    scaled_width = round_positive_half_up(float(np.float32(width) * scale))
    scaled_height = round_positive_half_up(float(np.float32(height) * scale))
    pad_x = (DETECTOR_SIZE - scaled_width) // 2
    pad_y = (DETECTOR_SIZE - scaled_height) // 2
    canvas = np.full((DETECTOR_SIZE, DETECTOR_SIZE, 3), 114, dtype=np.float32)
    canvas[pad_y:pad_y + scaled_height, pad_x:pad_x + scaled_width] = resize_bilinear(
        image,
        (0, 0, width, height),
        (scaled_width, scaled_height),
    )
    tensor = canvas.transpose(2, 0, 1)[None, ...] / np.float32(255.0)
    return tensor, {
        "scale": float(scale),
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


def feature_tensor(image: np.ndarray, detection: dict[str, float]) -> np.ndarray:
    height, width, _ = image.shape
    left = max(0, min(width, math.floor(detection["minX"] * width)))
    top = max(0, min(height, math.floor(detection["minY"] * height)))
    right = max(0, min(width, math.ceil(detection["maxX"] * width)))
    bottom = max(0, min(height, math.ceil(detection["maxY"] * height)))
    if right <= left or bottom <= top:
        raise ValueError("Detection produced an empty crop")
    values = resize_bilinear(
        image,
        (left, top, right, bottom),
        (FEATURE_SIZE, FEATURE_SIZE),
    )
    values /= np.float32(255.0)
    values = (values - FEATURE_MEAN) / FEATURE_STD
    return values.transpose(2, 0, 1)[None, ...]


def main() -> None:
    verify_bilinear_contract()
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
    image = np.asarray(Image.open(fixture).convert("RGB"), dtype=np.uint8)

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
            "bilinearContract": BILINEAR_CONTRACT,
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
