#!/bin/bash
set -euo pipefail

# Build the same sources without loading Xcode's IDE or simulator plug-ins.
repo_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
toolchain_dir="$DEVELOPER_DIR/Toolchains/XcodeDefault.xctoolchain/usr/bin"
sdk_dir="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
build_dir="$repo_dir/Build/Direct"
mkdir -p "$build_dir/Temporary" "$build_dir/ModuleCache" "$repo_dir/Release"
export TMPDIR="$build_dir/Temporary/"

staging_dir="$(mktemp -d "$build_dir/App.XXXXXX")"
app_dir="$staging_dir/FocusShield.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"

"$toolchain_dir/swiftc" \
    -sdk "$sdk_dir" -target arm64-apple-macosx13.0 \
    -swift-version 5 -O -whole-module-optimization \
    -module-cache-path "$build_dir/ModuleCache" \
    -module-name FocusShieldAgent -framework AppKit \
    "$repo_dir/Shared/FocusShieldState.swift" \
    "$repo_dir/Shared/ApplicationBlocker.swift" \
    "$repo_dir/FocusShieldAgent/main.swift" \
    -o "$app_dir/Contents/Resources/FocusShieldAgent"

"$toolchain_dir/swiftc" \
    -sdk "$sdk_dir" -target arm64-apple-macosx13.0 \
    -swift-version 5 -O -whole-module-optimization -parse-as-library \
    -module-cache-path "$build_dir/ModuleCache" \
    -module-name FocusShield -framework AppKit -framework SwiftUI \
    "$repo_dir/Shared/FocusShieldState.swift" \
    "$repo_dir/Shared/ApplicationBlocker.swift" \
    "$repo_dir/FocusShield/FocusShieldApp.swift" \
    "$repo_dir/FocusShield/Services/BackgroundHelperInstaller.swift" \
    "$repo_dir/FocusShield/Services/FocusBlockManager.swift" \
    "$repo_dir/FocusShield/Views/ContentView.swift" \
    -o "$app_dir/Contents/MacOS/FocusShield"

# Keep a precompiled copy of the existing app icon for builds without actool.
cp "$repo_dir/FocusShield/Resources/AppIcon.icns" "$app_dir/Contents/Resources/AppIcon.icns"

settings_path=":objects:100000000000000000000004:buildSettings"
version="$(/usr/libexec/PlistBuddy -c "Print $settings_path:MARKETING_VERSION" "$repo_dir/FocusShield.xcodeproj/project.pbxproj")"
build_number="$(/usr/libexec/PlistBuddy -c "Print $settings_path:CURRENT_PROJECT_VERSION" "$repo_dir/FocusShield.xcodeproj/project.pbxproj")"
cp "$repo_dir/FocusShield/Info.plist" "$app_dir/Contents/Info.plist"
/usr/libexec/PlistBuddy \
    -c 'Set :CFBundleDevelopmentRegion en' \
    -c 'Set :CFBundleExecutable FocusShield' \
    -c 'Set :CFBundleIdentifier com.example.FocusShield' \
    -c 'Set :CFBundleName FocusShield' \
    -c 'Set :CFBundlePackageType APPL' \
    -c "Set :CFBundleShortVersionString $version" \
    -c "Set :CFBundleVersion $build_number" \
    -c 'Set :LSMinimumSystemVersion 13.0' \
    -c 'Add :CFBundleIconFile string AppIcon' \
    -c 'Add :CFBundleSupportedPlatforms array' \
    -c 'Add :CFBundleSupportedPlatforms:0 string MacOSX' \
    "$app_dir/Contents/Info.plist"
printf 'APPL????' > "$app_dir/Contents/PkgInfo"

/usr/bin/codesign --force --sign - --identifier com.example.FocusShield.Agent "$app_dir/Contents/Resources/FocusShieldAgent"
/usr/bin/codesign --force --sign - --identifier com.example.FocusShield "$app_dir"
/usr/bin/codesign --verify --deep --strict "$app_dir"
"$toolchain_dir/lipo" -verify_arch arm64 "$app_dir/Contents/MacOS/FocusShield"
"$toolchain_dir/lipo" -verify_arch arm64 "$app_dir/Contents/Resources/FocusShieldAgent"

# Keep previous exports intact instead of merging old bundle contents.
if [[ -e "$repo_dir/Release/FocusShield.app" ]]; then
    mv "$repo_dir/Release/FocusShield.app" "$staging_dir/Previous-FocusShield.app"
fi
mv "$app_dir" "$repo_dir/Release/FocusShield.app"
/usr/bin/codesign --verify --deep --strict "$repo_dir/Release/FocusShield.app"
echo "App: $repo_dir/Release/FocusShield.app (version $version)"
