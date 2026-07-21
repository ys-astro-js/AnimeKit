#!/bin/sh
set -eu

ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "XcodeGen is required (brew install xcodegen)." >&2
  exit 1
fi
if ! command -v pod >/dev/null 2>&1; then
  echo "CocoaPods with a modern Ruby is required (brew install cocoapods)." >&2
  exit 1
fi

./Scripts/download-models.sh
./Scripts/download-coreml-models.sh
xcodegen generate
pod install --repo-update
if command -v brew >/dev/null 2>&1 && [ -d "$(brew --prefix cocoapods)/libexec" ]; then
  GEM_HOME="$(brew --prefix cocoapods)/libexec" "$(brew --prefix ruby)/bin/ruby" Pods/ObjectBox/setup.rb
else
  Pods/ObjectBox/setup.rb
fi

echo "Open AnimeAlbum.xcworkspace in Xcode."
