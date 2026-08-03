#!/bin/sh
set -eu

SCRIPT_DIRECTORY="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
ANDROID_ROOT="$(CDPATH= cd -- "$SCRIPT_DIRECTORY/../.." && pwd)"
PHASE0_ROOT="$ANDROID_ROOT/phase0"
. "$PHASE0_ROOT/qnn-build.lock"

: "${ORT_SOURCE_DIR:?Set ORT_SOURCE_DIR to an ONNX Runtime checkout}"
: "${QAIRT_SDK_ROOT:?Set QAIRT_SDK_ROOT to the Qualcomm AI Runtime SDK root}"
: "${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK root}"

ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/$ANDROID_NDK_VERSION}"
PHASE0_BUILD_DIR="${PHASE0_BUILD_DIR:-$PHASE0_ROOT/artifacts/ort-qnn-aar}"

fail() {
  echo "Phase 0 QNN AAR build error: $*" >&2
  exit 1
}

[ -d "$ORT_SOURCE_DIR/.git" ] || fail "ORT_SOURCE_DIR is not a Git checkout"
actual_ort_commit="$(git -C "$ORT_SOURCE_DIR" rev-parse HEAD)"
[ "$actual_ort_commit" = "$ORT_COMMIT" ] || fail \
  "ORT commit must be $ORT_COMMIT ($ORT_TAG), got $actual_ort_commit"

[ -f "$QAIRT_SDK_ROOT/sdk.yaml" ] || fail "QAIRT sdk.yaml is missing"
actual_qairt_version="$(sed -n 's/^version:[[:space:]]*//p' "$QAIRT_SDK_ROOT/sdk.yaml" | head -n 1 | tr -d '\r')"
case "$actual_qairt_version" in
  "$QAIRT_VERSION"|"${QAIRT_VERSION%.*}") ;;
  *) fail "QAIRT version must be $QAIRT_VERSION, got ${actual_qairt_version:-unknown}" ;;
esac

[ -f "$ANDROID_NDK_HOME/source.properties" ] || fail \
  "Android NDK $ANDROID_NDK_VERSION is missing at $ANDROID_NDK_HOME"
actual_ndk_version="$(sed -n 's/^Pkg.Revision[[:space:]]*=[[:space:]]*//p' "$ANDROID_NDK_HOME/source.properties" | head -n 1 | tr -d '\r')"
[ "$actual_ndk_version" = "$ANDROID_NDK_VERSION" ] || fail \
  "Android NDK must be $ANDROID_NDK_VERSION, got ${actual_ndk_version:-unknown}"

[ -d "$ANDROID_HOME/platforms/android-$ANDROID_TARGET_SDK" ] || fail \
  "Android SDK platform $ANDROID_TARGET_SDK is not installed"
command -v python3 >/dev/null || fail "python3 is required"
command -v cmake >/dev/null || fail "CMake 3.28 or newer is required"
command -v ninja >/dev/null || fail "Ninja is required"

python3 "$ORT_SOURCE_DIR/tools/ci_build/github/android/build_aar_package.py" \
  "$PHASE0_ROOT/qnn-aar-build-settings.json" \
  --config Release \
  --android_sdk_path "$ANDROID_HOME" \
  --android_ndk_path "$ANDROID_NDK_HOME" \
  --qnn_path "$QAIRT_SDK_ROOT" \
  --build_dir "$PHASE0_BUILD_DIR"

aar_path="$(find "$PHASE0_BUILD_DIR/aar_out/Release" -name '*.aar' -type f -print | head -n 1)"
[ -n "$aar_path" ] || fail "AAR was not produced"
shasum -a 256 "$aar_path" > "$PHASE0_BUILD_DIR/qnn-aar.sha256"
echo "QNN AAR: $aar_path"
echo "Checksum: $PHASE0_BUILD_DIR/qnn-aar.sha256"
