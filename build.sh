#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="dist/M3U8 Downloader.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" .build/module-cache
(
  cd Backend
  CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -mod=readonly -trimpath -buildvcs=false -o ../.build/m3u8-darwin-arm64 .
)
if [ ! -f .build/AppIcon.icns ] || [ Resources/GenerateIcon.swift -nt .build/AppIcon.icns ]; then
  mkdir -p .build/AppIcon.iconset
  xcrun swiftc -target arm64-apple-macosx11.0 -module-cache-path "$PWD/.build/module-cache" Resources/GenerateIcon.swift -o .build/GenerateIcon
  .build/GenerateIcon "$PWD/.build/icon.png"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" .build/icon.png --out ".build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" .build/icon.png --out ".build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns .build/AppIcon.iconset -o .build/AppIcon.icns
fi
xcrun swiftc -O -target arm64-apple-macosx11.0 \
  -module-cache-path "$PWD/.build/module-cache" \
  Sources/DownloadEngine.swift Sources/AppModel.swift Sources/ContentView.swift Sources/main.swift \
  -o "$APP/Contents/MacOS/M3U8Downloader"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp .build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp .build/m3u8-darwin-arm64 "$APP/Contents/Resources/m3u8-darwin-arm64"
cp Resources/THIRD-PARTY-NOTICES.txt "$APP/Contents/Resources/THIRD-PARTY-NOTICES.txt"
cp Backend/DEPENDENCY-NOTICES.txt "$APP/Contents/Resources/GO-DEPENDENCY-NOTICES.txt"
test -x ThirdParty/ffmpeg/ffmpeg || bash build-ffmpeg.sh
mkdir -p "$APP/Contents/Resources/FFmpeg"
cp ThirdParty/ffmpeg/ffmpeg ThirdParty/ffmpeg/LICENSE.txt ThirdParty/ffmpeg/README.txt ThirdParty/ffmpeg/SHA256.txt \
   ThirdParty/ffmpeg/ffmpeg-9.1.tar.xz "$APP/Contents/Resources/FFmpeg/"
cp build-ffmpeg.sh "$APP/Contents/Resources/FFmpeg/build-ffmpeg.sh"
chmod +x "$APP/Contents/MacOS/M3U8Downloader" "$APP/Contents/Resources/m3u8-darwin-arm64"
codesign --force --sign - "$APP/Contents/Resources/m3u8-darwin-arm64"
codesign --force --sign - "$APP/Contents/Resources/FFmpeg/ffmpeg"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
printf 'Built %s/%s\n' "$PWD" "$APP"
