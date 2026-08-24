#!/usr/bin/env python3
"""Prepare the Tiny-GAP FP16 ONNX graph for full Core ML EP placement."""

from __future__ import annotations

import argparse
import hashlib
import os
import pathlib

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper


EXPECTED_SOURCE_SHA256 = (
    "9f4f4ccd548d579a8f6c119aa11d77f132c5b6796fc2333bfc7becf243036c1d"
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=pathlib.Path)
    parser.add_argument("output", type=pathlib.Path)
    return parser.parse_args()


def sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def replace_metadata(model: onnx.ModelProto, key: str, value: str) -> None:
    entry = next((item for item in model.metadata_props if item.key == key), None)
    if entry is None:
        entry = model.metadata_props.add()
    entry.key = key
    entry.value = value


def rewrite_for_coreml(source: pathlib.Path) -> onnx.ModelProto:
    model = onnx.load(source)
    graph_input = model.graph.input[0]
    if graph_input.name != "input" or graph_input.type.tensor_type.elem_type != TensorProto.FLOAT16:
        raise ValueError("Unexpected Tiny-GAP input contract")
    graph_input.type.tensor_type.elem_type = TensorProto.FLOAT
    for node in model.graph.node:
        for index, name in enumerate(node.input):
            if name == "input":
                node.input[index] = "input_fp16"

    rewritten_nodes = [
        helper.make_node(
            "Cast",
            ["input"],
            ["input_fp16"],
            name="/InputCastFP16",
            to=TensorProto.FLOAT16,
        )
    ]
    removed_nodes = set()

    for node in model.graph.node:
        if node.name in {"/Constant", "/Shape", "/Expand"}:
            removed_nodes.add(node.name)
            continue

        if node.name == "/Div":
            if node.input[1] != "/Expand_output_0":
                raise ValueError("Unexpected final embedding normalization graph")
            node.input[1] = "/Clip_output_0"

        if node.op_type == "Flatten" and node.name in {"/Flatten", "/Flatten_1"}:
            axes_name = f"{node.name}_squeeze_axes"
            model.graph.initializer.append(
                numpy_helper.from_array(
                    np.asarray([2, 3], dtype=np.int64),
                    axes_name,
                )
            )
            node.op_type = "Squeeze"
            del node.attribute[:]
            node.input.append(axes_name)

        if node.name == "/ReduceL2":
            axes_name = "/ReduceL2_axes"
            model.graph.initializer.append(
                numpy_helper.from_array(
                    np.asarray([1], dtype=np.int64),
                    axes_name,
                )
            )
            rewritten_nodes.extend(
                [
                    helper.make_node(
                        "Mul",
                        [node.input[0], node.input[0]],
                        ["/ReduceL2_squared"],
                        name="/ReduceL2/Mul",
                    ),
                    helper.make_node(
                        "ReduceSum",
                        ["/ReduceL2_squared", axes_name],
                        ["/ReduceL2_sum"],
                        name="/ReduceL2/ReduceSum",
                        keepdims=1,
                    ),
                    helper.make_node(
                        "Sqrt",
                        ["/ReduceL2_sum"],
                        [node.output[0]],
                        name="/ReduceL2/Sqrt",
                    ),
                ]
            )
            continue

        rewritten_nodes.append(node)

    if removed_nodes != {"/Constant", "/Shape", "/Expand"}:
        raise ValueError(f"Unexpected shape nodes: {sorted(removed_nodes)}")

    del model.graph.node[:]
    model.graph.node.extend(rewritten_nodes)
    replace_metadata(
        model,
        "COREML_CACHE_KEY",
        hashlib.sha256(
            source.read_bytes() + b"tiny-gap-full-coreml-dynamic-fp32-interface-v2"
        ).hexdigest()[:32],
    )
    replace_metadata(model, "production_input_precision", "fp32-cast-to-fp16")
    onnx.checker.check_model(model)
    return model


def main() -> None:
    args = parse_args()
    source_hash = sha256(args.source)
    if source_hash != EXPECTED_SOURCE_SHA256:
        raise ValueError(f"Unexpected source SHA-256: {source_hash}")

    model = rewrite_for_coreml(args.source)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    temporary = args.output.with_name(f".{args.output.name}.tmp")
    onnx.save(model, temporary)
    os.replace(temporary, args.output)
    print(f"Prepared {args.output} ({sha256(args.output)})")


if __name__ == "__main__":
    main()
