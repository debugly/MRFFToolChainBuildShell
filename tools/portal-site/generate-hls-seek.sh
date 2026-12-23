#!/usr/bin/env bash
# Generate a 30-second fMP4 HLS stream with 3 s GOP and non-integer-us start_time
# for FSPlayer issue #117 (HLS seek rounding vs first_timestamp).
set -eu
ffmpeg_primary=$1
out=$2

ffmpeg_with_muxer() {
    local muxer=$1 candidate
    for candidate in "$ffmpeg_primary" "$(command -v ffmpeg 2>/dev/null)" /opt/homebrew/bin/ffmpeg /usr/local/bin/ffmpeg; do
        [[ -n "$candidate" && -x "$candidate" ]] || continue
        if "$candidate" -hide_banner -muxers 2>/dev/null | awk '{print $2}' | grep -qx "$muxer"; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

hls_ffmpeg=$(ffmpeg_with_muxer hls || true)
if [[ -z "$hls_ffmpeg" ]]; then
    echo "ERROR: no ffmpeg with the hls muxer found." >&2
    exit 1
fi
if [[ "$hls_ffmpeg" == */* ]]; then
    hls_ffmpeg=$(cd "$(dirname "$hls_ffmpeg")" && pwd)/$(basename "$hls_ffmpeg")
fi
if [[ "$ffmpeg_primary" == */* ]]; then
    ffmpeg_primary=$(cd "$(dirname "$ffmpeg_primary")" && pwd)/$(basename "$ffmpeg_primary")
fi

mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

"$ffmpeg_primary" -hide_banner -loglevel error -y \
    -f lavfi -i "testsrc2=size=640x360:rate=30:duration=30" \
    -c:v libx264 -preset veryfast -g 90 -pix_fmt yuv420p -an \
    "$tmp/clip.mp4"

rm -f "$out"/index*.m4s "$out/init.mp4" "$out/playlist.m3u8"

(
    cd "$out"
    "$hls_ffmpeg" -hide_banner -loglevel error -y \
        -i "$tmp/clip.mp4" -c copy -f hls \
        -hls_time 6 -hls_playlist_type vod \
        -hls_segment_type fmp4 -hls_flags independent_segments \
        -hls_segment_filename index%d.m4s \
        -hls_fmp4_init_filename init.mp4 \
        playlist.m3u8
)
