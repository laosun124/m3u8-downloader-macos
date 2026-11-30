#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# Official, unmodified source is shipped beside the standalone LGPL executable.
SOURCE="$PWD/.build/ffmpeg-9.1"
test -f ThirdParty/ffmpeg/ffmpeg-9.1.tar.xz
shasum -a 256 -c ThirdParty/ffmpeg/SHA256.txt
mkdir -p .build ThirdParty/ffmpeg
if [ ! -f "$SOURCE/configure" ]; then
  tar -xf ThirdParty/ffmpeg/ffmpeg-9.1.tar.xz -C .build
fi
cd "$SOURCE"
./configure --cc=clang --arch=arm64 --target-os=darwin \
  --extra-cflags=-mmacosx-version-min=11.0 --extra-ldflags=-mmacosx-version-min=11.0 \
  --disable-everything --disable-autodetect --disable-network --disable-doc --disable-debug \
  --disable-asm --disable-shared --enable-static --disable-avdevice \
  --disable-swscale --disable-swresample --disable-videotoolbox --disable-audiotoolbox \
  --enable-ffmpeg --enable-ffprobe --enable-protocol=file,pipe \
  --enable-demuxer=mpegts,mov --enable-muxer=mp4,mpegts,null \
  --enable-parser=h264,hevc,aac --enable-decoder=h264,hevc,aac \
  --enable-encoder=wrapped_avframe \
  --enable-bsf=aac_adtstoasc,h264_mp4toannexb,hevc_mp4toannexb,extract_extradata \
  --enable-filter=buffer,buffersink,abuffer,abuffersink,null,anull
make -j6 ffmpeg ffprobe
cp ffmpeg ffprobe "$OLDPWD/ThirdParty/ffmpeg/"
cp COPYING.LGPLv2.1 "$OLDPWD/ThirdParty/ffmpeg/LICENSE.txt"
codesign --force --sign - "$OLDPWD/ThirdParty/ffmpeg/ffmpeg"
codesign --force --sign - "$OLDPWD/ThirdParty/ffmpeg/ffprobe"
