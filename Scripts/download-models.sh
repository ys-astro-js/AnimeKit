#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
DEST="$ROOT/AnimeAlbum/Resources/Models"
mkdir -p "$DEST"

download() {
  url="$1"
  output="$2"
  curl -fL --retry 3 "$url" -o "$DEST/$output"
}

download "https://huggingface.co/deepghs/anime_head_detection/resolve/06604feee81983792a57c21081e539c0ae229833/head_detect_v2.0_n/model.onnx" "head_detect_v2.0_n.onnx"
download "https://huggingface.co/deepghs/ccip_onnx/resolve/eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned/model_feat.onnx" "ccip_caformer_24_feat.onnx"
download "https://huggingface.co/deepghs/ccip_onnx/resolve/eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned/model_metrics.onnx" "ccip_caformer_24_metrics.onnx"

verify() {
  expected="$1"
  file="$2"
  actual="$(shasum -a 256 "$DEST/$file" | awk '{print $1}')"
  if [ "$actual" != "$expected" ]; then
    echo "Checksum mismatch: $file" >&2
    exit 1
  fi
}

verify "69b069d15c9b97e0d7e6db33ac1c3fd480b1be67b078922c29beacfac81ad9ac" "head_detect_v2.0_n.onnx"
verify "4ea118d16496274f4f6e08d3afc768cc592389e8f7f32f8732ce2215c228ac5f" "ccip_caformer_24_feat.onnx"
verify "7e4646fdfbe369ad485b227ec47ac4092c98b8deef3af44e19fdbd8ba7bc25c1" "ccip_caformer_24_metrics.onnx"

ONNX_TOOLS="$(mktemp -d)"
trap 'rm -rf "$ONNX_TOOLS"' EXIT HUP INT TERM
python3 -m pip install --quiet --disable-pip-version-check --target "$ONNX_TOOLS" \
  'onnx==1.22.0' \
  'onnxconverter-common==1.16.0' \
  'onnxruntime==1.27.0'
PYTHONPATH="$ONNX_TOOLS" python3 "$ROOT/Scripts/staticize-coreml-inputs.py" "$DEST"
verify "c0a8743f152f2b131eeae6b6d01fc5c683b6247505a98a15f6d0c8784fc58c27" "head_detect_v2.0_n.onnx"
verify "5a0e5bc4090c2cb89f9cc9770b41f210b54bbafec550b3d25c6442251d3da808" "ccip_caformer_24_feat.onnx"
PYTHONPATH="$ONNX_TOOLS" python3 "$ROOT/Scripts/convert-detector-fp16.py" "$DEST"
verify "01c63f47d6dec4fb3880a8fe63344585a6ad6d2839a6733033507077a3e0be45" "head_detect_v2.0_n.onnx"
PYTHONPATH="$ONNX_TOOLS" python3 "$ROOT/Scripts/convert-ccip-feature-fp16.py" "$DEST"
verify "8d553d789d1e4e9213fb2d63eef1d437b1a7d06f90dcdade8bc457ef010010a3" "ccip_caformer_24_feat.onnx"

echo "Models downloaded and prepared for Core ML at $DEST"
