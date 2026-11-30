FFmpeg 9.1, built locally from unmodified official source.
License: GNU Lesser General Public License version 2.1 or later.
GPL and nonfree components are disabled. No external codec libraries are linked.

Official source: https://ffmpeg.org/releases/ffmpeg-9.1.tar.xz
Downloaded source SHA-256: recorded in SHA256.txt in the project.
The complete corresponding source archive is included in this directory.
The exact configuration/build commands are in build-ffmpeg.sh (also included).
To rebuild, place that script at the project root, place the tarball under
ThirdParty/ffmpeg/, then run bash build-ffmpeg.sh with Apple Command Line Tools.

Only the file/pipe protocols are enabled. This helper does not access the network.
It uses stream copy to remux the downloaded TS video/audio into standard MP4.
