#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="dist/M3U8 Downloader.app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
output="$PWD/dist/M3U8-Downloader-${version}-macOS-arm64.dmg"
staging=$(mktemp -d "$PWD/.build/dmg.XXXXXX")
trap 'rm -rf "$staging" "$staging.dmg"' EXIT

codesign --verify --deep --strict "$app"
ditto "$app" "$staging/M3U8 Downloader.app"
ln -s /Applications "$staging/Applications"
# Write to a temporary image so that a failed build leaves an existing DMG intact.
hdiutil create -quiet -srcfolder "$staging" -volname 'M3U8 Downloader' -format UDZO "$staging.dmg"
hdiutil verify "$staging.dmg"
mv -f "$staging.dmg" "$output"
printf 'Packaged %s\n' "$output"
