#!/bin/zsh
# Builds a universal (Apple silicon + Intel) Thock.app and a release zip.
#   ./build.sh            -> build/Thock.app and build/Thock-<version>.zip
#   ./build.sh --install  -> also copies Thock.app into ~/Applications
set -e
cd "$(dirname "$0")"
VERSION=1.0.1
APP=build/Thock.app
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -target arm64-apple-macos13.0 main.swift -o build/Thock-arm64
swiftc -O -swift-version 5 -target x86_64-apple-macos13.0 main.swift -o build/Thock-x86_64
lipo -create build/Thock-arm64 build/Thock-x86_64 -output "$APP/Contents/MacOS/Thock"
rm build/Thock-arm64 build/Thock-x86_64

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Thock</string>
  <key>CFBundleDisplayName</key><string>Thock</string>
  <key>CFBundleIdentifier</key><string>io.github.shilp-tech.thock</string>
  <key>CFBundleExecutable</key><string>Thock</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"
ditto -c -k --keepParent "$APP" "build/Thock-$VERSION.zip"
echo "Built build/Thock-$VERSION.zip  sha256: $(shasum -a 256 build/Thock-$VERSION.zip | cut -d' ' -f1)"

if [[ "$1" == "--install" ]]; then
  mkdir -p ~/Applications
  rm -rf ~/Applications/Thock.app
  cp -R "$APP" ~/Applications/
  echo "Installed to ~/Applications/Thock.app"
fi
