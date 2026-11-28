#!/bin/bash
set -euo pipefail

# Build and package a local Apple Silicon release. Run from any directory:
#   bash Scripts/package-release.sh
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
build_dir="$repo_dir/Build"
mkdir -p "$build_dir"
package_dir="$(mktemp -d "$build_dir/Package.XXXXXX")"
mkdir -p "$package_dir/Temporary" "$package_dir/Payload/Applications"
export TMPDIR="$package_dir/Temporary/"

# Some Macs retain a deleted Command Line Tools selection after installing Xcode.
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
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$built_app/Contents/Info.plist")"
package_path="$repo_dir/FocusShield-$version-AppleSilicon.pkg"

/usr/bin/ditto "$built_app" "$package_dir/Payload/Applications/FocusShield.app"

# Disable relocation explicitly: a copy on a mounted DMG must never redirect
# installation away from /Applications/FocusShield.app.
cat > "$package_dir/components.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array>
    <dict>
        <key>RootRelativeBundlePath</key>
        <string>Applications/FocusShield.app</string>
        <key>BundleIsRelocatable</key>
        <false/>
        <key>BundleIsVersionChecked</key>
        <true/>
        <key>BundleHasStrictIdentifier</key>
        <true/>
        <key>BundleOverwriteAction</key>
        <string>upgrade</string>
    </dict>
</array>
</plist>
PLIST

/usr/bin/pkgbuild \
    --root "$package_dir/Payload" \
    --component-plist "$package_dir/components.plist" \
    --identifier com.example.FocusShield.pkg \
    --version "$version" \
    --install-location / \
    --ownership recommended \
    "$package_path"

echo "Installer: $package_path"
echo "Package staging: $package_dir"
