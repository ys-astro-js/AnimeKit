# Bundled models

Run `Scripts/download-models.sh` to prepare the production models:

- `head_detect_v2.0_n_yv11.mlpackage`
- `ccip_caformer_24_feat.onnx`
- `ccip_caformer_24_metrics.onnx`

The detector is exported from the fixed `head_detect_v2.0_n_yv11/model.pt` checkpoint with `coremltools` as an FP16 MLProgram. Its contract is RGB 640x640 input and Float32 `[1, 5, 8400]` output. Core ML NMS is disabled because Swift owns confidence filtering and NMS. The CCIP feature model uses CPU+GPU and the metric model remains on the ONNX Runtime path.

`head_detect_v2.0_n.onnx` is still prepared in this directory for Android's independent model contract, but the iOS target excludes it from the app bundle.

The conversion environment is pinned to Python 3.12/3.13, PyTorch 2.7.0, torchvision 0.22.0, Ultralytics 8.4.115, coremltools 9.0, and NumPy 2.3.5. Conversion validates the package contract and compares a deterministic input against the PyTorch checkpoint before installing the generated package.

The head detector is MIT licensed. CCIP is OpenRAIL licensed. See `AnimeAlbum/Resources/ModelLicenses.md`.

Core ML's public API does not expose live GPU/NPU utilization, so device placement still needs to be confirmed with Instruments on the target iPhone.
