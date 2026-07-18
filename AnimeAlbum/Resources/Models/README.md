# Bundled models

Run `Scripts/download-models.sh` before generating the Xcode project. The script pins and verifies these files:

- `head_detect_v2.0_n.onnx`
- `ccip_caformer_24_feat.onnx`
- `ccip_caformer_24_metrics.onnx`

The CCIP files come from `deepghs/ccip_onnx/ccip-caformer-24-randaug-pruned`.

The head detector is MIT licensed. CCIP is OpenRAIL licensed. See `AnimeAlbum/Resources/ModelLicenses.md`.
