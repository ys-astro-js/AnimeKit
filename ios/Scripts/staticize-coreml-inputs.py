#!/usr/bin/env python3
import hashlib
import pathlib
import sys

import onnx


MODEL_SHAPES = {
    "head_detect_v2.0_n.onnx": (1, 3, 640, 640),
    "ccip_caformer_24_feat.onnx": (1, 3, 384, 384),
}


def staticize(model_path: pathlib.Path, dimensions: tuple[int, ...]) -> None:
    source_bytes = model_path.read_bytes()
    model = onnx.load_from_string(source_bytes)
    model_input = model.graph.input[0]
    shape = model_input.type.tensor_type.shape
    if len(shape.dim) != len(dimensions):
        raise ValueError(f"{model_path.name}: expected rank {len(dimensions)}, got {len(shape.dim)}")

    for dimension, value in zip(shape.dim, dimensions):
        dimension.ClearField("dim_param")
        dimension.dim_value = value

    cache_material = source_bytes + repr(dimensions).encode("ascii")
    cache_key = hashlib.sha256(cache_material).hexdigest()[:32]
    retained_metadata = [entry for entry in model.metadata_props if entry.key != "COREML_CACHE_KEY"]
    del model.metadata_props[:]
    model.metadata_props.extend(retained_metadata)
    metadata = model.metadata_props.add()
    metadata.key = "COREML_CACHE_KEY"
    metadata.value = cache_key

    onnx.checker.check_model(model)
    temporary_path = model_path.with_suffix(".coreml-static.onnx")
    onnx.save(model, temporary_path)
    temporary_path.replace(model_path)
    print(f"Prepared {model_path.name} for Core ML MLProgram input {dimensions}")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: staticize-coreml-inputs.py MODELS_DIRECTORY")
    models_directory = pathlib.Path(sys.argv[1])
    for filename, dimensions in MODEL_SHAPES.items():
        staticize(models_directory / filename, dimensions)


if __name__ == "__main__":
    main()
