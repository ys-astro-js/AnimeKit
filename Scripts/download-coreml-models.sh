#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
DEST="$ROOT/AnimeAlbum/Resources/Models"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
mkdir -p "$DEST"

download() {
  url="$1"
  output="$2"
  curl -fL --retry 3 "$url" -o "$WORK/$output"
}

verify() {
  expected="$1"
  file="$2"
  actual="$(shasum -a 256 "$WORK/$file" | awk '{print $1}')"
  if [ "$actual" != "$expected" ]; then
    echo "Checksum mismatch: $file" >&2
    exit 1
  fi
}

download \
  "https://huggingface.co/deepghs/anime_head_detection/resolve/06604feee81983792a57c21081e539c0ae229833/head_detect_v2.0_n/model.pt" \
  "head_detect_v2.0_n.pt"
download \
  "https://huggingface.co/deepghs/ccip_onnx/resolve/eb2acdd29af1703388d3d0c04221add322bc9110/ccip-caformer-24-randaug-pruned/model.ckpt" \
  "ccip_caformer_24.ckpt"

verify "33e5147f01a7c0556cd849fe738e37a74debdc1c63b4827eb11fedde12525640" "head_detect_v2.0_n.pt"
verify "c5fdd52d208617ab6d93c39865db2caf71192176aa944b7dd69df98896ee170d" "ccip_caformer_24.ckpt"

CCIP_SOURCE="$WORK/imgutils-source"
CCIP_SOURCE_REVISION="33eef61f2b13cde0ac6c588d1486f4f3dd3ed8d2"
for source_file in \
  zoo/ccip/model.py \
  zoo/ccip/backbone.py \
  zoo/ccip/caformer.py \
  zoo/ccip/attention_pool.py \
  zoo/monochrome/metaformer.py \
  zoo/monochrome/metaformer_timm.py
do
  mkdir -p "$CCIP_SOURCE/$(dirname "$source_file")"
  curl -fL --retry 3 \
    "https://raw.githubusercontent.com/deepghs/imgutils/$CCIP_SOURCE_REVISION/$source_file" \
    -o "$CCIP_SOURCE/$source_file"
done
touch "$CCIP_SOURCE/zoo/__init__.py"
touch "$CCIP_SOURCE/zoo/ccip/__init__.py"
touch "$CCIP_SOURCE/zoo/monochrome/__init__.py"

if ! command -v uv >/dev/null 2>&1; then
  echo "uv is required (brew install uv)." >&2
  exit 1
fi

uv run --isolated --python 3.11 \
  --with 'numpy==1.26.4' \
  --with 'torch==2.5.0' \
  --with 'torchvision==0.20.0' \
  --with 'coremltools==9.0' \
  --with 'ultralytics==8.3.198' \
  --with 'timm==0.6.13' \
  --with 'einops==0.8.1' \
  python "$ROOT/Scripts/convert-native-coreml.py" \
    --detector-checkpoint "$WORK/head_detect_v2.0_n.pt" \
    --ccip-checkpoint "$WORK/ccip_caformer_24.ckpt" \
    --ccip-source-root "$CCIP_SOURCE" \
    --output-directory "$DEST"

echo "Native Core ML models generated at $DEST"
