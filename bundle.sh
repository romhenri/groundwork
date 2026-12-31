#!/bin/sh
# Builds dist/Groundwork.app (unsigned) and dist/Groundwork.zip from the Swift package. No Xcode needed.
set -eu
VERSION="${VERSION:-0.1.0}"
APP=dist/Groundwork.app
rm -rf dist && mkdir -p "$APP/Contents/MacOS"
# Universal binary: one build per arch, then lipo (`--arch a --arch b` would need Xcode's xcbuild).
for arch in arm64 x86_64; do
  swift build -c release --triple "$arch-apple-macosx14.0"
  # Ask SwiftPM where it built: the folder differs between versions, and may be shared by both archs.
  cp "$(swift build -c release --triple "$arch-apple-macosx14.0" --show-bin-path)/Groundwork" ".build/Groundwork-$arch"
done
lipo -create -output "$APP/Contents/MacOS/Groundwork" .build/Groundwork-arm64 .build/Groundwork-x86_64
# App icon: render the 1024px master, downscale into an iconset, pack as .icns.
ICONSET=.build/AppIcon.iconset
rm -rf "$ICONSET" && mkdir -p "$ICONSET" "$APP/Contents/Resources"
"$APP/Contents/MacOS/Groundwork" --render-icon .build/icon-1024.png
for px in 16 32 128 256 512; do
  sips -z $px $px .build/icon-1024.png --out "$ICONSET/icon_${px}x${px}.png" >/dev/null
  sips -z $((px * 2)) $((px * 2)) .build/icon-1024.png --out "$ICONSET/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
# Translations: English is the source language, pt-BR ships as Localizable.strings.
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Groundwork</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>pt-BR</string></array>
  <key>CFBundleIdentifier</key><string>dev.groundwork.Groundwork</string>
  <key>CFBundleExecutable</key><string>Groundwork</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP" # ad-hoc: required to launch on Apple Silicon, not a Developer ID
(cd dist && ditto -c -k --keepParent Groundwork.app Groundwork.zip)
echo "built $APP"
