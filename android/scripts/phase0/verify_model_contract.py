#!/usr/bin/env python3
"""Verify Phase 0 model bytes and, when available, ONNX graph metadata."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any


REPOSITORY_ROOT = Path(__file__).resolve().parents[3]
DEFAULT_CONTRACT = REPOSITORY_ROOT / "android/phase0/model-contract.json"


def parse_arguments() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--contract", type=Path, default=DEFAULT_CONTRACT)
    parser.add_argument(
        "--require-onnx",
        action="store_true",
        help="fail instead of skipping graph checks when the onnx package is absent",
    )
    return parser.parse_args()


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def tensor_contract(value: Any, tensor_proto: Any) -> dict[str, Any]:
    tensor_type = value.type.tensor_type
    shape: list[int | str] = []
    for dimension in tensor_type.shape.dim:
        if dimension.HasField("dim_value"):
            shape.append(dimension.dim_value)
        elif dimension.HasField("dim_param"):
            shape.append(dimension.dim_param)
        else:
            shape.append("?")
    return {
        "name": value.name,
        "dtype": tensor_proto.DataType.Name(tensor_type.elem_type),
        "shape": shape,
    }


def verify_graph(path: Path, expected: dict[str, Any], onnx: Any) -> list[str]:
    model = onnx.load(path, load_external_data=False)
    onnx.checker.check_model(model)
    actual_inputs = [tensor_contract(value, onnx.TensorProto) for value in model.graph.input]
    actual_outputs = [tensor_contract(value, onnx.TensorProto) for value in model.graph.output]
    actual_opsets = {entry.domain: entry.version for entry in model.opset_import}
    actual_metadata = {entry.key: entry.value for entry in model.metadata_props}
    errors: list[str] = []
    if actual_inputs != expected["inputs"]:
        errors.append(f"inputs: expected {expected['inputs']}, got {actual_inputs}")
    if actual_outputs != expected["outputs"]:
        errors.append(f"outputs: expected {expected['outputs']}, got {actual_outputs}")
    if actual_opsets != expected["opsets"]:
        errors.append(f"opsets: expected {expected['opsets']}, got {actual_opsets}")
    for key, value in expected["requiredMetadata"].items():
        if actual_metadata.get(key) != value:
            errors.append(
                f"metadata {key}: expected {value!r}, got {actual_metadata.get(key)!r}"
            )
    return errors


def main() -> int:
    arguments = parse_arguments()
    contract_path = arguments.contract.resolve()
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    model_root = REPOSITORY_ROOT / contract["modelRoot"]
    failures: list[str] = []

    try:
        import onnx  # type: ignore[import-not-found]
    except ImportError:
        onnx = None
        if arguments.require_onnx:
            failures.append(
                "onnx package is required; install android/phase0/requirements-model-contract.txt"
            )

    for expected in contract["models"]:
        path = model_root / expected["file"]
        prefix = expected["file"]
        if not path.is_file():
            failures.append(f"{prefix}: missing {path}")
            continue
        actual_size = path.stat().st_size
        if actual_size != expected["sizeBytes"]:
            failures.append(
                f"{prefix}: size expected {expected['sizeBytes']}, got {actual_size}"
            )
        actual_hash = sha256(path)
        if actual_hash != expected["sha256"]:
            failures.append(
                f"{prefix}: sha256 expected {expected['sha256']}, got {actual_hash}"
            )
        if onnx is not None:
            failures.extend(
                f"{prefix}: {error}" for error in verify_graph(path, expected, onnx)
            )

    if failures:
        for failure in failures:
            print(f"ERROR: {failure}", file=sys.stderr)
        return 1
    graph_status = "with ONNX graph checks" if onnx is not None else "hashes only"
    print(f"Phase 0 model contract verified ({graph_status}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
