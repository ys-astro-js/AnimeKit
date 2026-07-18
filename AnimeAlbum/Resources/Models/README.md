# Bundled models

Run `Scripts/download-models.sh` before generating the Xcode project. The script pins and verifies these files:

- `head_detect_v2.0_n.onnx`
- `ccip_caformer_24_feat.onnx`
- `ccip_caformer_24_metrics.onnx`

The CCIP files come from `deepghs/ccip_onnx/ccip-caformer-24-randaug-pruned`.

The head detector is MIT licensed. CCIP is OpenRAIL licensed. See `AnimeAlbum/Resources/ModelLicenses.md`.

The download script first constant-folds the detector's static anchor grid, then converts the model to FP16 internally while retaining FP32 input and output tensors. This keeps the model in one Core ML partition on the Neural Engine without changing the app's tensor interface.

The CCIP feature model is also optimized and converted to FP16 internally with FP32 input and output tensors. The FP16 MLProgram avoids the Core ML FP32 GPU runtime crash and executes the full feature graph on the GPU.

See `Docs/ModelRuntimeChanges.md` for the accelerator policy, performance measurements, numerical comparisons, and regression analysis.
