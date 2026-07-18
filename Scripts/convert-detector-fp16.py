#!/usr/bin/env python3
import hashlib
import pathlib
import sys

import onnx
from onnx import TensorProto
from onnxconverter_common import float16
import onnxruntime as ort


DETECTOR_FILENAME = "head_detect_v2.0_n.onnx"


def replace_metadata(model: onnx.ModelProto, key: str, value: str) -> None:
    retained_metadata = [entry for entry in model.metadata_props if entry.key != key]
    del model.metadata_props[:]
    model.metadata_props.extend(retained_metadata)
    metadata = model.metadata_props.add()
    metadata.key = key
    metadata.value = value


def convert(model_path: pathlib.Path) -> None:
    source_bytes = model_path.read_bytes()
    optimized_path = model_path.with_suffix(".ort-basic.onnx")
    session_options = ort.SessionOptions()
    session_options.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_BASIC
    session_options.optimized_model_filepath = str(optimized_path)
    try:
        ort.InferenceSession(
            str(model_path),
            sess_options=session_options,
            providers=["CPUExecutionProvider"],
        )
        optimized = onnx.load(optimized_path)
    finally:
        optimized_path.unlink(missing_ok=True)

    remaining_expands = [node.name for node in optimized.graph.node if node.op_type == "Expand"]
    if remaining_expands:
        raise ValueError(f"Detector anchor grid was not constant-folded: {remaining_expands}")

    converted = float16.convert_float_to_float16(optimized, keep_io_types=True)

    model_input = converted.graph.input[0].type.tensor_type
    model_output = converted.graph.output[0].type.tensor_type
    if model_input.elem_type != TensorProto.FLOAT or model_output.elem_type != TensorProto.FLOAT:
        raise ValueError("Detector input and output must remain FLOAT")

    cache_material = source_bytes + b"detector-ort-basic-fp16-io-fp32-v2"
    replace_metadata(converted, "COREML_CACHE_KEY", hashlib.sha256(cache_material).hexdigest()[:32])
    replace_metadata(converted, "ANIME_ALBUM_PRECISION", "FP16_INTERNAL_FP32_IO")

    onnx.checker.check_model(converted)
    temporary_path = model_path.with_suffix(".fp16.onnx")
    onnx.save(converted, temporary_path)
    temporary_path.replace(model_path)
    print(f"Converted {model_path.name} to FP16 internals with FP32 input and output")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: convert-detector-fp16.py MODELS_DIRECTORY")
    convert(pathlib.Path(sys.argv[1]) / DETECTOR_FILENAME)


if __name__ == "__main__":
    main()
