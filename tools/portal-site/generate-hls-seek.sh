#!/usr/bin/env bash
# Generate a 30-second fMP4 HLS stream with 3 s GOP and non-integer-us start_time
# for FSPlayer issue #117 (HLS seek rounding vs first_timestamp).
set -eu
ffmpeg=$1
out=$2
if [[ "$ffmpeg" == */* ]]; then
    ffmpeg=$(cd "$(dirname "$ffmpeg")" && pwd)/$(basename "$ffmpeg")
fi
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

"$ffmpeg" -hide_banner -loglevel error -y \
    -f lavfi -i "testsrc2=size=640x360:rate=30:duration=30" \
    -c:v libx264 -preset veryfast -g 90 -pix_fmt yuv420p -an \
    "$tmp/clip.mp4"

rm -f "$out"/index*.m4s "$out/init.mp4" "$out/playlist.m3u8"

(
    cd "$out"
    "$ffmpeg" -hide_banner -loglevel error -y \
        -i "$tmp/clip.mp4" -c copy -f hls \
        -hls_time 6 -hls_playlist_type vod \
        -hls_segment_type fmp4 -hls_flags independent_segments \
        -hls_segment_filename index%d.m4s \
        -hls_fmp4_init_filename init.mp4 \
        playlist.m3u8
)
