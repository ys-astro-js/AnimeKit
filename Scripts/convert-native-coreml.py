#!/usr/bin/env python3
"""Convert the pinned detector and CCIP checkpoints to native ML Programs."""

from __future__ import annotations

import argparse
import pathlib
import shutil
import sys
import types

import coremltools as ct
import numpy as np
import torch
import torch.nn.functional as torch_functional
from ultralytics import YOLO
from ultralytics.nn.modules.block import C2f


DETECTOR_OUTPUT = "head_detect_v2_0_n_ane.mlpackage"
CCIP_OUTPUT = "ccip_caformer_24_feat_gpu.mlpackage"


def convert_detector(checkpoint: pathlib.Path, destination: pathlib.Path) -> None:
    class RawPredictionHead(torch.nn.Module):
        def __init__(self, model: torch.nn.Module):
            super().__init__()
            self.layers = model.model[:-1]
            self.saved_indices = model.save
            self.head = model.model[-1]

        def forward(self, input_tensor: torch.Tensor):
            current = input_tensor
            saved = []
            for layer in self.layers:
                if layer.f != -1:
                    if isinstance(layer.f, int):
                        current = saved[layer.f]
                    else:
                        current = [current if index == -1 else saved[index] for index in layer.f]
                current = layer(current)
                saved.append(current if layer.i in self.saved_indices else None)
            features = [saved[index] for index in self.head.f]
            return tuple(
                torch.cat((self.head.cv2[index](feature), self.head.cv3[index](feature)), dim=1)
                for index, feature in enumerate(features)
            )

    def decode_raw(outputs: list[np.ndarray]) -> np.ndarray:
        decoded_levels = []
        for raw, stride in zip(outputs, (8.0, 16.0, 32.0)):
            batch, channels, height, width = raw.shape
            if channels != 65:
                raise RuntimeError(f"unexpected detector raw channels: {raw.shape}")
            boxes = raw[:, :64].reshape(batch, 4, 16, height * width)
            boxes -= boxes.max(axis=2, keepdims=True)
            probabilities = np.exp(boxes)
            probabilities /= probabilities.sum(axis=2, keepdims=True)
            distances = (probabilities * np.arange(16, dtype=np.float32)[None, None, :, None]).sum(axis=2)
            grid_x, grid_y = np.meshgrid(
                np.arange(width, dtype=np.float32) + 0.5,
                np.arange(height, dtype=np.float32) + 0.5,
            )
            anchors = np.stack((grid_x.reshape(-1), grid_y.reshape(-1)))
            x1 = anchors[0][None, :] - distances[:, 0]
            y1 = anchors[1][None, :] - distances[:, 1]
            x2 = anchors[0][None, :] + distances[:, 2]
            y2 = anchors[1][None, :] + distances[:, 3]
            xywh = np.stack(
                ((x1 + x2) / 2, (y1 + y2) / 2, x2 - x1, y2 - y1)
                , axis=1
            ) * stride
            logits = raw[:, 64:, :, :].reshape(batch, 1, height * width)
            confidence = 1 / (1 + np.exp(-logits))
            decoded_levels.append(np.concatenate((xywh, confidence), axis=1))
        return np.concatenate(decoded_levels, axis=2)

    yolo = YOLO(str(checkpoint))
    source_model = yolo.model.float().eval()

    def c2f_without_split(self, input_tensor: torch.Tensor) -> torch.Tensor:
        # Core ML otherwise receives a dynamic channel-slice after cv1. The
        # slice keeps the complete detector graph on CPU, so express the two
        # constant channel ranges as independent projections instead.
        convolution = self.cv1.conv
        normalization = self.cv1.bn

        def project(start: int, end: int) -> torch.Tensor:
            projected = torch_functional.conv2d(
                input_tensor,
                convolution.weight[start:end],
                None if convolution.bias is None else convolution.bias[start:end],
                convolution.stride,
                convolution.padding,
                convolution.dilation,
                convolution.groups,
            )
            projected = torch_functional.batch_norm(
                projected,
                normalization.running_mean[start:end],
                normalization.running_var[start:end],
                normalization.weight[start:end],
                normalization.bias[start:end],
                training=False,
                momentum=normalization.momentum,
                eps=normalization.eps,
            )
            return self.cv1.act(projected)

        outputs = [project(0, self.c), project(self.c, self.c * 2)]
        outputs.extend(block(outputs[-1]) for block in self.m)
        return self.cv2(torch.cat(outputs, dim=1))

    for module in source_model.modules():
        if isinstance(module, C2f):
            module.forward = types.MethodType(c2f_without_split, module)

    model = RawPredictionHead(source_model).eval()
    example = torch.zeros((1, 3, 640, 640), dtype=torch.float32)
    with torch.inference_mode():
        source_output = source_model(example)
        expected = source_output[0].detach().cpu().numpy()
        traced = torch.jit.trace(model, example, strict=True)

    converted = ct.convert(
        traced,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS18,
        compute_precision=ct.precision.FLOAT16,
        compute_units=ct.ComputeUnit.CPU_AND_NE,
        inputs=[ct.TensorType(name="images", shape=example.shape, dtype=np.float32)],
        outputs=[
            ct.TensorType(name="p3", dtype=np.float32),
            ct.TensorType(name="p4", dtype=np.float32),
            ct.TensorType(name="p5", dtype=np.float32),
        ],
    )
    converted.author = "deepghs checkpoint; converted for AnimeAlbum"
    converted.short_description = "Anime head detector (Core ML CPU+ANE, B1)"
    converted.input_description["images"] = "FP32 RGB tensor in [0, 1], NCHW 1x3x640x640"
    for name, stride in zip(("p3", "p4", "p5"), (8, 16, 32)):
        converted.output_description[name] = f"FP32 raw YOLO head at stride {stride}"

    output = destination / DETECTOR_OUTPUT
    if output.exists():
        shutil.rmtree(output)
    converted.save(output)

    prediction_values = converted.predict({"images": example.numpy()})
    prediction = decode_raw([prediction_values[name] for name in ("p3", "p4", "p5")])
    if prediction.shape != expected.shape:
        raise RuntimeError(
            f"detector Core ML output shape changed: {prediction.shape}, expected {expected.shape}"
        )
    mean_absolute_error = float(np.mean(np.abs(expected - prediction)))
    if not np.isfinite(mean_absolute_error) or mean_absolute_error > 1.0:
        raise RuntimeError(
            f"detector Core ML conversion MAE is too high: {mean_absolute_error}"
        )
    print(f"Detector B1 conversion zero-input MAE: {mean_absolute_error:.8f}")


def load_ccip_feature(source_root: pathlib.Path, checkpoint: pathlib.Path) -> torch.nn.Module:
    # The CAFormer source imports OpenAI CLIP even though this checkpoint does
    # not use it. A small stub keeps the conversion dependency set focused.
    clip_stub = types.ModuleType("clip")
    clip_stub.available_models = lambda: []
    sys.modules.setdefault("clip", clip_stub)
    sys.path.insert(0, str(source_root))

    from zoo.monochrome.metaformer import CAFormerBuilder

    original_init = CAFormerBuilder.__init__

    def offline_init(self, *args, **kwargs):
        original_init(self, *args, **kwargs)
        self.create_model_args["pretrained"] = False

    CAFormerBuilder.__init__ = offline_init
    from zoo.ccip.attention_pool import AttentionPool2d
    from zoo.ccip.model import CCIP
    from zoo.monochrome.metaformer_timm import Attention, LayerNormGeneral, StarReLU

    def star_relu_without_pow(self, input_tensor: torch.Tensor) -> torch.Tensor:
        activated = self.relu(input_tensor)
        return self.scale * activated * activated + self.bias

    def attention_without_split(self, input_tensor: torch.Tensor) -> torch.Tensor:
        batch, height, width, channels = input_tensor.shape
        tokens = height * width
        flattened = input_tensor.reshape(batch, tokens, channels)
        dimension = self.attention_dim
        weight = self.qkv.weight
        bias = self.qkv.bias
        query = torch_functional.linear(
            flattened,
            weight[:dimension],
            None if bias is None else bias[:dimension],
        )
        key = torch_functional.linear(
            flattened,
            weight[dimension : dimension * 2],
            None if bias is None else bias[dimension : dimension * 2],
        )
        value = torch_functional.linear(
            flattened,
            weight[dimension * 2 :],
            None if bias is None else bias[dimension * 2 :],
        )
        query = query.reshape(batch, tokens, self.num_heads, self.head_dim).transpose(1, 2)
        key = key.reshape(batch, tokens, self.num_heads, self.head_dim).transpose(1, 2)
        value = value.reshape(batch, tokens, self.num_heads, self.head_dim).transpose(1, 2)
        output = torch_functional.scaled_dot_product_attention(
            query,
            key,
            value,
            dropout_p=0.0,
        ).transpose(1, 2).reshape(batch, height, width, dimension)
        return self.proj_drop(self.proj(output))

    def attention_pool_without_split(self, input_tensor: torch.Tensor) -> torch.Tensor:
        batch, channels, _, _ = input_tensor.shape
        tokens = input_tensor.flatten(start_dim=2).permute(2, 0, 1)
        pooled = tokens.mean(dim=0, keepdim=True)
        sequence = torch.cat((pooled, tokens), dim=0)
        sequence = sequence + self.positional_embedding[:, None, :].to(sequence.dtype)
        query_input = pooled + self.positional_embedding[0][None, None, :].to(pooled.dtype)
        query = self.q_proj(query_input)
        key = self.k_proj(sequence)
        value = self.v_proj(sequence)
        head_dimension = channels // self.num_heads
        query = query.permute(1, 0, 2).reshape(batch, 1, self.num_heads, head_dimension).transpose(1, 2)
        key = key.permute(1, 0, 2).reshape(batch, -1, self.num_heads, head_dimension).transpose(1, 2)
        value = value.permute(1, 0, 2).reshape(batch, -1, self.num_heads, head_dimension).transpose(1, 2)
        output = torch_functional.scaled_dot_product_attention(
            query,
            key,
            value,
            dropout_p=0.0,
        ).transpose(1, 2).reshape(batch, 1, channels)
        return self.c_proj(output).reshape(batch, -1)

    StarReLU.forward = star_relu_without_pow
    Attention.forward = attention_without_split
    AttentionPool2d.forward = attention_pool_without_split

    model = CCIP("caformer").eval()
    state = torch.load(checkpoint, map_location="cpu", weights_only=True)
    prefix = "module._orig_mod."
    if state and all(key.startswith(prefix) for key in state):
        state = {key[len(prefix) :]: value for key, value in state.items()}
    model.load_state_dict(state, strict=True)

    def replace_layer_norms(parent: torch.nn.Module) -> None:
        for name, child in list(parent.named_children()):
            if isinstance(child, LayerNormGeneral):
                if child.normalized_dim != (-1,):
                    raise RuntimeError(
                        f"unsupported CCIP LayerNorm dimensions: {child.normalized_dim}"
                    )
                normalized_shape = tuple(child.weight.shape) if child.weight is not None else ()
                replacement = torch.nn.LayerNorm(
                    normalized_shape,
                    eps=child.eps,
                    elementwise_affine=child.use_scale or child.use_bias,
                    bias=child.use_bias,
                )
                if child.weight is not None:
                    replacement.weight.data.copy_(child.weight.data)
                if child.bias is not None:
                    replacement.bias.data.copy_(child.bias.data)
                setattr(parent, name, replacement)
            else:
                replace_layer_norms(child)

    replace_layer_norms(model)
    return model.feature.eval()


def convert_ccip(
    source_root: pathlib.Path,
    checkpoint: pathlib.Path,
    destination: pathlib.Path,
) -> None:
    feature = load_ccip_feature(source_root, checkpoint)
    example = torch.zeros((1, 3, 384, 384), dtype=torch.float32)
    with torch.inference_mode():
        traced = torch.jit.trace(feature, example, strict=True)
        expected = feature(example).detach().cpu().numpy()

    converted = ct.convert(
        traced,
        convert_to="mlprogram",
        minimum_deployment_target=ct.target.iOS18,
        compute_precision=ct.precision.FLOAT16,
        compute_units=ct.ComputeUnit.CPU_AND_GPU,
        inputs=[ct.TensorType(name="input", shape=example.shape, dtype=np.float32)],
        outputs=[ct.TensorType(name="output", dtype=np.float32)],
    )
    converted.author = "deepghs checkpoint; converted for AnimeAlbum"
    converted.short_description = "CCIP CAFormer-24 feature extractor (Core ML CPU+GPU, B1)"
    converted.input_description["input"] = "FP32 normalized RGB tensor, NCHW 1x3x384x384"
    converted.output_description["output"] = "FP32 768-dimensional CCIP embedding per input"

    output = destination / CCIP_OUTPUT
    if output.exists():
        shutil.rmtree(output)
    converted.save(output)

    # On Apple silicon this also compiles and executes the package. A zero
    # input catches graph/output drift without requiring private test images.
    validation_model = ct.models.MLModel(
        str(output),
        compute_units=ct.ComputeUnit.CPU_AND_GPU,
    )
    prediction = validation_model.predict({"input": example.numpy()})["output"]
    cosine = float(
        np.dot(expected.reshape(-1), prediction.reshape(-1))
        / (np.linalg.norm(expected) * np.linalg.norm(prediction))
    )
    if not np.isfinite(cosine) or cosine < 0.999:
        raise RuntimeError(
            f"CCIP B1 Core ML cosine similarity is too low: {cosine}"
        )
    print(f"CCIP B1 conversion cosine similarity: {cosine:.8f}")


def validate_package(path: pathlib.Path) -> None:
    compute_units = (
        ct.ComputeUnit.CPU_AND_NE
        if path.name.startswith("head_detect")
        else ct.ComputeUnit.CPU_AND_GPU
    )
    model = ct.models.MLModel(str(path), compute_units=compute_units)
    spec = model.get_spec()
    if spec.WhichOneof("Type") != "mlProgram":
        raise RuntimeError(f"{path.name} is not an ML Program")
    inputs = [feature.name for feature in spec.description.input]
    outputs = [feature.name for feature in spec.description.output]
    expected_outputs = 3 if path.name.startswith("head_detect") else 1
    if len(inputs) != 1 or len(outputs) != expected_outputs:
        raise RuntimeError(
            f"{path.name} must have one input and {expected_outputs} output(s)"
        )
    print(f"Validated {path.name}: input={inputs[0]}, outputs={outputs}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--detector-checkpoint", type=pathlib.Path, required=True)
    parser.add_argument("--ccip-checkpoint", type=pathlib.Path, required=True)
    parser.add_argument("--ccip-source-root", type=pathlib.Path, required=True)
    parser.add_argument("--output-directory", type=pathlib.Path, required=True)
    args = parser.parse_args()
    args.output_directory.mkdir(parents=True, exist_ok=True)

    convert_detector(args.detector_checkpoint, args.output_directory)
    convert_ccip(args.ccip_source_root, args.ccip_checkpoint, args.output_directory)
    validate_package(args.output_directory / DETECTOR_OUTPUT)
    validate_package(args.output_directory / CCIP_OUTPUT)


if __name__ == "__main__":
    main()
