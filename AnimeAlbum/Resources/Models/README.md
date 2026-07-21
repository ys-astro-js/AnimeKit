# Bundled models

Run `Scripts/download-models.sh` to prepare the production ONNX models:

- `head_detect_v2.0_n.onnx`
- `ccip_caformer_24_feat.onnx`
- `ccip_caformer_24_metrics.onnx`

The production detector uses the optimized ONNX model at batch 1 through the Core ML execution provider (CPU+Neural Engine, CPU EP fallback disabled). The CCIP feature model uses CPU+GPU and the metric model remains on the ONNX Runtime path as well.

Run `Scripts/download-coreml-models.sh` to create the native B1 reference packages:

- `head_detect_v2_0_n_ane.mlpackage`
- `ccip_caformer_24_feat_gpu.mlpackage`

The packages are generated locally and ignored by Git. They are B1 reference models used by the on-device Compute Plan report. Production inference uses the B1 ONNX Runtime Core ML path for both detector and CCIP, while detector work overlaps CCIP embedding work.

The head detector is MIT licensed. CCIP is OpenRAIL licensed. See `AnimeAlbum/Resources/ModelLicenses.md`.

Core ML's public API does not expose live GPU/NPU utilization, so device placement still needs to be confirmed with Instruments on the target iPhone.
