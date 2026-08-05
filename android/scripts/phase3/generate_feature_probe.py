#!/usr/bin/env python3
"""Generate the pinned feature-model output for an exactly reproducible input tensor."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
import onnxruntime as ort

FEATURE_SIZE = 384
FEATURE_DIMENSIONS = 768
REPEATING_PATTERN = np.asarray([-1.0, -0.5, 0.0, 0.5, 1.0], dtype=np.float32)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repository-root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    arguments = parser.parse_args()
    root = arguments.repository_root.resolve()
    contract = json.loads((root / "android/phase0/model-contract.json").read_text(encoding="utf-8"))
    feature = next(model for model in contract["models"] if model["runtimeName"] == "FEATURE")
    model_path = root / contract["modelRoot"] / feature["file"]
    shape = (1, 3, FEATURE_SIZE, FEATURE_SIZE)
    value_count = int(np.prod(shape))
    probe = np.resize(REPEATING_PATTERN, value_count).reshape(shape).astype(np.float32)

    session_options = ort.SessionOptions()
    session_options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_BASIC
    session = ort.InferenceSession(
        str(model_path),
        sess_options=session_options,
        providers=["CPUExecutionProvider"],
    )
    embedding = session.run(
        [feature["outputs"][0]["name"]],
        {feature["inputs"][0]["name"]: probe},
    )[0][0]
    if embedding.shape != (FEATURE_DIMENSIONS,):
        raise RuntimeError(f"Unexpected feature output shape: {embedding.shape}")

    payload = {
        "schemaVersion": 1,
        "generator": {
            "onnxruntime": ort.__version__,
            "numpy": np.__version__,
            "provider": "CPUExecutionProvider",
            "graphOptimization": "ORT_ENABLE_BASIC",
        },
        "model": {
            "file": feature["file"],
            "sha256": sha256(model_path),
        },
        "input": {
            "shape": list(shape),
            "repeatingPattern": REPEATING_PATTERN.astype(float).tolist(),
        },
        "embedding": embedding.astype(float).tolist(),
    }
    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
