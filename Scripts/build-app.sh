#!/bin/bash
set -euo pipefail

# Build a standalone app that can be dragged straight into Applications.
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
if [[ "${1:-}" == "--direct" ]]; then
    exec /bin/bash "$repo_dir/Scripts/build-app-direct.sh"
fi
if [[ $# -ne 0 ]]; then
    echo "Usage: bash Scripts/build-app.sh [--direct]" >&2
    exit 1
fi
build_dir="$repo_dir/Build"
mkdir -p "$build_dir/Temporary" "$repo_dir/Release"
export TMPDIR="$build_dir/Temporary/"

developer_dir="${DEVELOPER_DIR:-$(/usr/bin/xcode-select --print-path 2>/dev/null || true)}"
if [[ ! -x "$developer_dir/usr/bin/xcodebuild" ]]; then
    developer_dir="/Applications/Xcode.app/Contents/Developer"
fi
if [[ ! -x "$developer_dir/usr/bin/xcodebuild" ]]; then
    echo "Full Xcode is required. Set DEVELOPER_DIR to its Contents/Developer directory." >&2
    exit 1
fi
export DEVELOPER_DIR="$developer_dir"

"$DEVELOPER_DIR/usr/bin/xcodebuild" \
    -project "$repo_dir/FocusShield.xcodeproj" \
    -scheme FocusShield \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$build_dir/ReleaseDerivedData" \
    ARCHS=arm64 \
    ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY=- \
    DEVELOPMENT_TEAM= \
    CODE_SIGNING_ALLOWED=YES \
    CODE_SIGNING_REQUIRED=YES \
    CLANG_MODULE_CACHE_PATH="$build_dir/ModuleCache" \
    SWIFT_MODULE_CACHE_PATH="$build_dir/ModuleCache" \
    build

built_app="$build_dir/ReleaseDerivedData/Build/Products/Release/FocusShield.app"
/usr/bin/codesign --verify --deep --strict "$built_app"
/usr/bin/lipo -verify_arch arm64 "$built_app/Contents/MacOS/FocusShield"
/usr/bin/ditto "$built_app" "$repo_dir/Release/FocusShield.app"
/usr/bin/codesign --verify --deep --strict "$repo_dir/Release/FocusShield.app"

echo "App: $repo_dir/Release/FocusShield.app"
echo "Quit Focus Shield, then drag this app into Applications and replace the previous copy."
