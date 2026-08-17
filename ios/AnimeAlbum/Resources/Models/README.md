# Bundled models

Run `Scripts/download-models.sh` to prepare the production models:

- `head_detect_v2.0_n_yv11.mlpackage`
- `tiny_gap_single_arcface_stage3x1_fp16.onnx`
- `ccip_caformer_24_feat.onnx`
- `ccip_caformer_24_metrics.onnx`

The detector is exported from the fixed `head_detect_v2.0_n_yv11/model.pt` checkpoint with `coremltools` as an FP16 MLProgram. Its contract is RGB 640x640 input and Float32 `[1, 5, 8400]` output. Core ML NMS is disabled because Swift owns confidence filtering and NMS.

The iOS embedding path uses the dynamic-batch Tiny-GAP FP16 model through ONNX Runtime's Core ML EP on CPU+GPU. Its production interface accepts ImageNet-normalized Float32 RGB `[batch, 3, 256, 256]`, casts to the model's FP16 graph, and returns L2-normalized Float32 `[batch, 768]`. The Float32 boundary is required because ONNX Runtime Objective-C 1.27 does not expose its C runtime's Float16 tensor input type. `prepare-tiny-gap-coreml-onnx.py` adds that Core ML-compatible cast and replaces three equivalent shape/normalization graph patterns so CPU fallback can remain disabled. Set `TINY_GAP_MODEL_SOURCE` to the supplied `model_fp16.onnx` when preparing a clean checkout.

`head_detect_v2.0_n.onnx` and the CCIP ONNX files are still prepared in this directory for Android's independent model contract, but the iOS target excludes them from the app bundle.

The conversion environment is pinned to Python 3.12/3.13, PyTorch 2.7.0, torchvision 0.22.0, Ultralytics 8.4.115, coremltools 9.0, and NumPy 2.3.5. Conversion validates the package contract and compares a deterministic input against the PyTorch checkpoint before installing the generated package.

The head detector is MIT licensed. Tiny-GAP redistribution and its upstream DINOv3/timm model terms require review. CCIP remains OpenRAIL licensed for the Android artifact. See `AnimeAlbum/Resources/ModelLicenses.md`.

Core ML's public API does not expose live GPU/NPU utilization, so device placement still needs to be confirmed with Instruments on the target iPhone.
