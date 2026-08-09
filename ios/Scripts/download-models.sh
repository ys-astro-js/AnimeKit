#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
DEST="$ROOT/AnimeAlbum/Resources/Models"
mkdir -p "$DEST"

TOOLS="$(mktemp -d)"
trap 'rm -rf "$TOOLS"' EXIT HUP INT TERM

download() {
  url="$1"
  destination="$2"
  curl -fL --retry 3 "$url" -o "$destination"
}

DETECTOR_CHECKPOINT="$TOOLS/head_detect_v2.0_n_yv11.pt"
download "https://huggingface.co/deepghs/anime_head_detection/resolve/06604feee81983792a57c21081e539c0ae229833/head_detect_v2.0_n/model.onnx" "$DEST/head_detect_v2.0_n.onnx"
download "https://huggingface.co/deepghs/anime_head_detection/resolve/06604feee81983792a57c21081e539c0ae229833/head_detect_v2.0_n_yv11/model.pt" "$DETECTOR_CHECKPOINT"
download "https://huggingface.co/deepghs/ccip_onnx/resolve/eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned/model_feat.onnx" "$DEST/ccip_caformer_24_feat.onnx"
download "https://huggingface.co/deepghs/ccip_onnx/resolve/eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned/model_metrics.onnx" "$DEST/ccip_caformer_24_metrics.onnx"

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
actual_checkpoint="$(shasum -a 256 "$DETECTOR_CHECKPOINT" | awk '{print $1}')"
if [ "$actual_checkpoint" != "5a036fac847b494ca6500c6aeb9849bf380bbc6f5ede52b8c1e90c10d3bb027b" ]; then
  echo "Checksum mismatch: head_detect_v2.0_n_yv11/model.pt" >&2
  exit 1
fi

ONNX_TOOLS="$TOOLS/onnx"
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

TINY_GAP_OUTPUT="tiny_gap_single_arcface_stage3x1_fp16.onnx"
if [ -n "${TINY_GAP_MODEL_SOURCE:-}" ]; then
  PYTHONPATH="$ONNX_TOOLS" python3 \
    "$ROOT/Scripts/prepare-tiny-gap-coreml-onnx.py" \
    "$TINY_GAP_MODEL_SOURCE" \
    "$DEST/$TINY_GAP_OUTPUT"
elif [ ! -f "$DEST/$TINY_GAP_OUTPUT" ]; then
  echo "Tiny-GAP source model is required." >&2
  echo "Set TINY_GAP_MODEL_SOURCE to model_fp16.onnx and run this script again." >&2
  exit 1
fi
verify "d04f109267fcbdeea345c63fda95b50f1e2f96ee15c9c5943a52b610fe21ea4b" "$TINY_GAP_OUTPUT"

if [ -n "${COREML_PYTHON:-}" ]; then
  coreml_python="$COREML_PYTHON"
elif command -v python3.13 >/dev/null 2>&1; then
  coreml_python="$(command -v python3.13)"
elif command -v python3.12 >/dev/null 2>&1; then
  coreml_python="$(command -v python3.12)"
else
  echo "Python 3.12 or 3.13 is required for the Core ML conversion." >&2
  echo "Set COREML_PYTHON to a compatible interpreter and run this script again." >&2
  exit 1
fi

COREML_TOOLS="$TOOLS/coreml"
"$coreml_python" -m pip install --quiet --disable-pip-version-check --target "$COREML_TOOLS" \
  'numpy==2.3.5' \
  'torch==2.7.0' \
  'torchvision==0.22.0' \
  'ultralytics==8.4.115' \
  'coremltools==9.0'
mkdir -p "$TOOLS/ultralytics" "$TOOLS/matplotlib" "$TOOLS/cache" "$TOOLS/tmp"
PYTHONPATH="$COREML_TOOLS" \
YOLO_CONFIG_DIR="$TOOLS/ultralytics" \
MPLCONFIGDIR="$TOOLS/matplotlib" \
XDG_CACHE_HOME="$TOOLS/cache" \
TMPDIR="$TOOLS/tmp" \
  "$coreml_python" "$ROOT/Scripts/convert-head-detector-coreml.py" "$DETECTOR_CHECKPOINT" "$DEST"

echo "Models downloaded and prepared at $DEST"
