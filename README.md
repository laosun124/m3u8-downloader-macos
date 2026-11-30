# M3U8 Downloader for macOS

A native macOS app that downloads an M3U8 media playlist and saves it as a standard MP4. It runs on Apple Silicon Macs with macOS 13 Ventura or later.

## Install and use

1. Download the Apple Silicon DMG from [Releases](../../releases).
2. Open the disk image and drag **M3U8 Downloader** into **Applications**.
3. Open the app, paste the direct M3U8 playlist URL, enter a file name, and choose a folder.
4. Click **Start Download**. When the file is saved, open it or show it in Finder.

The app uses an ad hoc signature. If macOS blocks the first launch, use **System Settings → Privacy & Security → Open Anyway** after verifying the source of the download.

## Features

- Download progress, cancellation, and an activity log.
- Adjustable connection count, URL mode, and an optional Cookie header under **Advanced Settings**.
- Checks for missing segments before packaging the video and audio into MP4 without re-encoding.
- Checks that macOS can decode a sample of the output. The app saves a result only after these checks pass.
- **Repair Existing File** repackages a local TS file or an older mislabeled MP4 and keeps the original.
- Existing files with the same name are preserved. The app numbers new copies automatically.

The downloader supports MPEG-TS media playlists. For a master playlist with several quality levels, use the URL of a media playlist. DRM, fragmented MP4, and separate video and audio playlists are unsupported. Compatibility mode resolves relative segment URLs from the server root. Try it if the default mode cannot find the segments.

The app remembers the save folder, connection count, and URL mode. The URL and Cookie header are kept in memory. The local Go helper receives them as arguments during the download. The activity log masks URLs and suppresses key and cookie details.

## Build from source

On an Apple Silicon Mac, install the Xcode Command Line Tools and [Go 1.27](https://go.dev/dl/). From the repository root, run:

```sh
bash build.sh
bash package-dmg.sh
```

`build.sh` builds the English SwiftUI app, the English Go download engine, and the bundled FFmpeg helper. The first build downloads the Go module dependencies. The app and disk image are written to `dist/`. Users of the packaged app only need the DMG.

With Python 3 installed, run the local integration tests after building:

```sh
python3 Tests/run.py
```

The tests serve synthetic MPEG-TS segments over localhost and check downloading, MP4 creation, playback validation, cancellation, duplicate names, and file repair.

## Third-party code

The Go engine is adapted from [llychao/m3u8-downloader](https://github.com/llychao/m3u8-downloader/tree/f52ce109307d53b0405c99a12f367d990b021490). Its MIT license is in `Backend/LICENSE`.

The app includes an offline FFmpeg 9.1 executable built from the official source archive under LGPL-2.1-or-later. The complete corresponding source archive, license, checksum record, and build instructions are included in `ThirdParty/ffmpeg/` and in the app bundle. See [third-party notices](Resources/THIRD-PARTY-NOTICES.txt).
