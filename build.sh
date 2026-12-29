#!/bin/zsh
# Builds build/Echo.app. With "install", also copies it to /Applications.
set -euo pipefail
cd "${0:A:h}"
# SwiftUI in the macOS 27 SDK needs full Xcode; the 26 SDK builds with the Command Line Tools alone.
export SDKROOT="${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk}"
[[ -f Models/en-ru-uk.tzf ]] || ./get-models.sh
swift build -c release --product Echo
app=build/Echo.app
mkdir -p $app/Contents/MacOS $app/Contents/Resources/Models build/AppIcon.iconset
cp .build/release/Echo $app/Contents/MacOS/Echo
otool -l $app/Contents/MacOS/Echo | grep -q "@executable_path/../Frameworks" ||
  install_name_tool -add_rpath @executable_path/../Frameworks $app/Contents/MacOS/Echo
cp Resources/Info.plist $app/Contents/Info.plist
cp Models/{en-ru-uk.tzf,silero_vad.onnx,tinylid.bin,tinypar.tpar} $app/Contents/Resources/Models/
mkdir -p $app/Contents/Frameworks
ditto Vendor/whisper/whisper.xcframework/macos-arm64_x86_64/whisper.framework $app/Contents/Frameworks/whisper.framework
lipo $app/Contents/Frameworks/whisper.framework/Versions/A/whisper -thin arm64 -output build/whisper-arm64   # half the size
strip -x build/whisper-arm64
mv build/whisper-arm64 $app/Contents/Frameworks/whisper.framework/Versions/A/whisper
strip -x $app/Contents/MacOS/Echo
cp Resources/CREDITS.txt $app/Contents/Resources/
cp Vendor/tinyasr/LICENSE $app/Contents/Resources/TinyASR-LICENSE.txt
swift Resources/icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o $app/Contents/Resources/AppIcon.icns
# A key of its own, so macOS keeps Echo's permissions across updates.
if [[ -f Signing/murmur.keychain-db ]]; then
  security unlock-keychain -p murmur "$PWD/Signing/murmur.keychain-db"
  id=$(openssl x509 -in Signing/cert.pem -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
  sign=(--keychain "$PWD/Signing/murmur.keychain-db" --sign $id)
else
  sign=(--sign -)
fi
codesign --force $sign $app/Contents/Frameworks/whisper.framework
codesign --force $sign $app
codesign --verify --strict $app
echo "Built $PWD/$app"
if [[ "${1:-}" == install ]]; then
  ditto $app /Applications/Echo.app
  echo "Installed /Applications/Echo.app"
fi
