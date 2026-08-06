#!/usr/bin/env python3
import pathlib
import shutil
import sys
import tempfile

import coremltools as ct
import numpy as np
from PIL import Image
import torch
from ultralytics import YOLO


MODEL_FILENAME = "head_detect_v2.0_n_yv11.mlpackage"
INPUT_NAME = "image"
OUTPUT_NAME = "output0"
IMAGE_SIZE = 640
OUTPUT_SHAPE = [1, 5, 8400]
SOURCE_REPOSITORY = "deepghs/anime_head_detection"
SOURCE_REVISION = "06604feee81983792a57c21081e539c0ae229833"
SOURCE_ARTIFACT = "head_detect_v2.0_n_yv11/model.pt"


def validate_contract(model: ct.models.MLModel) -> None:
    spec = model.get_spec()
    inputs = list(spec.description.input)
    outputs = list(spec.description.output)
    if len(inputs) != 1 or inputs[0].name != INPUT_NAME:
        raise ValueError(f"Unexpected detector inputs: {[item.name for item in inputs]}")
    image_type = inputs[0].type.imageType
    if image_type.width != IMAGE_SIZE or image_type.height != IMAGE_SIZE:
        raise ValueError(
            f"Unexpected detector image size: {image_type.width}x{image_type.height}"
        )
    if (
        len(outputs) != 1
        or outputs[0].name != OUTPUT_NAME
        or list(outputs[0].type.multiArrayType.shape) != OUTPUT_SHAPE
    ):
        raise ValueError(
            "Unexpected detector outputs: "
            f"{[(item.name, list(item.type.multiArrayType.shape)) for item in outputs]}"
        )
    args = spec.description.metadata.userDefined.get("args", "")
    if "'nms': False" not in args:
        raise ValueError(f"Core ML detector must be exported without NMS: {args}")


def rename_output_and_record_source(
    exported_path: pathlib.Path,
    destination_path: pathlib.Path,
) -> None:
    exported = ct.models.MLModel(str(exported_path), skip_model_load=True)
    spec = exported.get_spec()
    generated_output = spec.description.output[0].name
    if generated_output != OUTPUT_NAME:
        ct.utils.rename_feature(spec, generated_output, OUTPUT_NAME)
    metadata = spec.description.metadata.userDefined
    metadata["ANIME_KIT_SOURCE_REPOSITORY"] = SOURCE_REPOSITORY
    metadata["ANIME_KIT_SOURCE_REVISION"] = SOURCE_REVISION
    metadata["ANIME_KIT_SOURCE_ARTIFACT"] = SOURCE_ARTIFACT
    metadata["ANIME_KIT_POSTPROCESSING"] = "Swift NMS"
    renamed = ct.models.MLModel(
        spec,
        weights_dir=exported.weights_dir,
        skip_model_load=True,
    )
    renamed.save(str(destination_path))


def validate_numerics(source_path: pathlib.Path, package_path: pathlib.Path) -> None:
    random = np.random.default_rng(20260807)
    image_values = random.integers(
        0,
        256,
        size=(IMAGE_SIZE, IMAGE_SIZE, 3),
        dtype=np.uint8,
    )
    image = Image.fromarray(image_values)
    source_model = YOLO(source_path).model.eval().float()
    source_input = (
        torch.from_numpy(image_values)
        .permute(2, 0, 1)
        .unsqueeze(0)
        .float()
        / 255.0
    )
    with torch.no_grad():
        source_output = source_model(source_input)[0].detach().cpu().numpy()

    coreml_model = ct.models.MLModel(
        str(package_path),
        compute_units=ct.ComputeUnit.CPU_ONLY,
    )
    validate_contract(coreml_model)
    coreml_output = coreml_model.predict({INPUT_NAME: image})[OUTPUT_NAME]
    if list(coreml_output.shape) != OUTPUT_SHAPE or not np.isfinite(coreml_output).all():
        raise ValueError(f"Invalid Core ML detector output: {coreml_output.shape}")

    absolute_error = np.abs(source_output - coreml_output)
    box_mae = float(absolute_error[:, :4, :].mean())
    box_max = float(absolute_error[:, :4, :].max())
    confidence_max = float(absolute_error[:, 4:, :].max())
    if box_mae > 1.0 or box_max > 20.0 or confidence_max > 0.001:
        raise ValueError(
            "Core ML detector numerical drift exceeded limits: "
            f"box_mae={box_mae}, box_max={box_max}, "
            f"confidence_max={confidence_max}"
        )
    print(
        "Validated Core ML detector against PyTorch: "
        f"box_mae={box_mae:.6f}, box_max={box_max:.6f}, "
        f"confidence_max={confidence_max:.9f}"
    )


def install_package(candidate: pathlib.Path, destination: pathlib.Path) -> None:
    staging = destination.parent / f".{destination.name}.staging"
    backup = destination.parent / f".{destination.name}.backup"
    for generated_path in (staging, backup):
        if generated_path.exists():
            shutil.rmtree(generated_path)
    shutil.copytree(candidate, staging)
    if destination.exists():
        destination.rename(backup)
    try:
        staging.rename(destination)
    except BaseException:
        if backup.exists() and not destination.exists():
            backup.rename(destination)
        raise
    finally:
        if staging.exists():
            shutil.rmtree(staging)
    if backup.exists():
        shutil.rmtree(backup)


def convert(source_path: pathlib.Path, destination_directory: pathlib.Path) -> None:
    destination_directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="animekit-coreml-") as temporary:
        workspace = pathlib.Path(temporary)
        checkpoint = workspace / "model.pt"
        shutil.copy2(source_path, checkpoint)
        exported_path = pathlib.Path(
            YOLO(checkpoint).export(
                format="coreml",
                imgsz=IMAGE_SIZE,
                batch=1,
                nms=False,
                quantize=16,
                device="cpu",
            )
        )
        candidate = workspace / MODEL_FILENAME
        rename_output_and_record_source(exported_path, candidate)
        validate_numerics(checkpoint, candidate)
        install_package(candidate, destination_directory / MODEL_FILENAME)
    print(f"Created {destination_directory / MODEL_FILENAME}")


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(
            "usage: convert-head-detector-coreml.py SOURCE_PT MODELS_DIRECTORY"
        )
    convert(pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]))


if __name__ == "__main__":
    main()
