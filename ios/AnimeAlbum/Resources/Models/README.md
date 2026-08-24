# Bundled models

Run `Scripts/download-models.sh` to prepare the production models:

- `head_detect_v2.0_n_yv11.mlpackage`
- `tiny_gap_single_arcface_stage3x1_fp16.onnx`
- `ccip_caformer_24_feat.onnx`
- `ccip_caformer_24_metrics.onnx`

The detector is exported from the fixed `head_detect_v2.0_n_yv11/model.pt` checkpoint with `coremltools` as an FP16 MLProgram. Its contract is RGB 640x640 input and Float32 `[1, 5, 8400]` output. Core ML NMS is disabled because Swift owns confidence filtering and NMS.

The iOS embedding path uses the supplied Phase 2 rejection-heavy FP16 model through ONNX Runtime's Core ML EP on CPU+GPU. Its source SHA-256 is `9f4f4ccd548d579a8f6c119aa11d77f132c5b6796fc2333bfc7becf243036c1d`. The stable bundle filename is retained so existing project resources do not need to change. Its production interface accepts ImageNet-normalized Float32 RGB `[batch, 3, 256, 256]`, casts to the model's FP16 graph, and returns L2-normalized Float32 `[batch, 768]`. The Float32 boundary is required because ONNX Runtime Objective-C 1.27 does not expose its C runtime's Float16 tensor input type. `prepare-tiny-gap-coreml-onnx.py` adds that Core ML-compatible cast and replaces three equivalent shape/normalization graph patterns so CPU fallback can remain disabled. The resulting production SHA-256 is `1067c4e3620f2827df30d9ea65aad47f4d61a96c69d2a25bda5f40866b52fe8b`. Set `TINY_GAP_MODEL_SOURCE` to the supplied `model_fp16.onnx` when preparing a clean checkout.

Character matching uses exact cosine top-1 identity selection. A pinned linear verifier uses up to the top 32 similarities as NAC confidence features and may only accept or reject that top-1 identity. OPTICS and verifier values are recorded in `Docs/tiny-gap-single-arcface-stage3x1-fp16-metrics.json`.

`head_detect_v2.0_n.onnx` and the CCIP ONNX files are still prepared in this directory for Android's independent model contract, but the iOS target excludes them from the app bundle.

The conversion environment is pinned to Python 3.12/3.13, PyTorch 2.7.0, torchvision 0.22.0, Ultralytics 8.4.115, coremltools 9.0, and NumPy 2.3.5. Conversion validates the package contract and compares a deterministic input against the PyTorch checkpoint before installing the generated package.

The head detector is MIT licensed. Phase 2 model redistribution and its upstream DINOv3/timm model terms require review. CCIP remains OpenRAIL licensed for the Android artifact. See `AnimeAlbum/Resources/ModelLicenses.md`.

Core ML's public API does not expose live GPU/NPU utilization, so device placement still needs to be confirmed with Instruments on the target iPhone.
