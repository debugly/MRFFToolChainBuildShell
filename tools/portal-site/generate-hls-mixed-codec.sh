#!/usr/bin/env bash
# Generate two 60-second mixed-codec fMP4 HLS playlists for FSPlayer issue #118
# (mid-stream #EXT-X-DISCONTINUITY + #EXT-X-MAP codec switch at 30 s):
#   - h264-hevc-opus.m3u8        : H.264+Opus (0-30s) -> HEVC+Opus (30-60s)
#   - h264-hevc-audiochange.m3u8 : H.264+Opus (0-30s) -> HEVC+AAC  (30-60s)
set -eu
ffmpeg_primary=$1
out=$2

ffmpeg_supports_all() {
    local candidate=$1 enc
    [[ -n "$candidate" && -x "$candidate" ]] || return 1
    "$candidate" -hide_banner -muxers 2>/dev/null | awk '{print $2}' | grep -qx hls || return 1
    for enc in libx264 libx265 libopus aac; do
        "$candidate" -hide_banner -encoders 2>/dev/null | awk '{print $2}' | grep -qx "$enc" || return 1
    done
    return 0
}

mix_ffmpeg=""
for candidate in "$ffmpeg_primary" "$(command -v ffmpeg 2>/dev/null)" /opt/homebrew/bin/ffmpeg /usr/local/bin/ffmpeg; do
    if ffmpeg_supports_all "$candidate"; then
        mix_ffmpeg=$candidate
        break
    fi
done

if [[ -z "$mix_ffmpeg" ]]; then
    echo "ERROR: no ffmpeg with hls muxer + libx264/libx265/libopus/aac encoders found." >&2
    exit 1
fi
if [[ "$mix_ffmpeg" == */* ]]; then
    mix_ffmpeg=$(cd "$(dirname "$mix_ffmpeg")" && pwd)/$(basename "$mix_ffmpeg")
fi

mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

SIZE=1280x720
RATE=30
DUR=30
GOP=90
HLS_TIME=6

# 1) Three 30s clips:
#    clipA: SMPTE bars (H.264) + 440 Hz (Opus)
#    clipB: gradients  (HEVC)  + 660 Hz (Opus)
#    clipC: gradients  (HEVC)  + 660 Hz (AAC)
"$mix_ffmpeg" -hide_banner -loglevel error -y \
    -f lavfi -i "smptebars=size=${SIZE}:rate=${RATE}:duration=${DUR}" \
    -f lavfi -i "sine=frequency=440:sample_rate=48000:duration=${DUR}" \
    -c:v libx264 -preset veryfast -g "$GOP" -pix_fmt yuv420p \
    -c:a libopus -b:a 120k -ac 2 -shortest "$tmp/clipA.mp4"

"$mix_ffmpeg" -hide_banner -loglevel error -y \
    -f lavfi -i "gradients=size=${SIZE}:rate=${RATE}:duration=${DUR}" \
    -f lavfi -i "sine=frequency=660:sample_rate=48000:duration=${DUR}" \
    -c:v libx265 -preset veryfast -g "$GOP" -pix_fmt yuv420p \
    -c:a libopus -b:a 120k -ac 2 -shortest "$tmp/clipB.mp4"

"$mix_ffmpeg" -hide_banner -loglevel error -y \
    -f lavfi -i "gradients=size=${SIZE}:rate=${RATE}:duration=${DUR}" \
    -f lavfi -i "sine=frequency=660:sample_rate=48000:duration=${DUR}" \
    -c:v libx265 -preset veryfast -g "$GOP" -pix_fmt yuv420p \
    -c:a aac -b:a 128k -ac 2 -shortest "$tmp/clipC.mp4"

rm -f "$out"/a-index*.m4s "$out"/b-index*.m4s "$out"/c-index*.m4s \
      "$out"/init-a.mp4 "$out"/init-b.mp4 "$out"/init-c.mp4 \
      "$out/h264-hevc-opus.m3u8" "$out/h264-hevc-audiochange.m3u8"

# 2) Segment each clip into fMP4 segments + init section (prefixes a / b / c)
(
    cd "$out"
    for x in A:a B:b C:c; do
        src=${x%%:*}
        pfx=${x##*:}
        "$mix_ffmpeg" -hide_banner -loglevel error -y \
            -i "$tmp/clip${src}.mp4" -c copy -f hls \
            -hls_time "$HLS_TIME" -hls_playlist_type vod \
            -hls_segment_type fmp4 -hls_flags independent_segments \
            -hls_segment_filename "${pfx}-index%d.m4s" \
            -hls_fmp4_init_filename "init-${pfx}.mp4" \
            "${pfx}-playlist.m3u8"
        rm -f "${pfx}-playlist.m3u8"
    done

    # 3) Stitch playlists: first 30s from a, next 30s from b or c with DISCONTINUITY + new EXT-X-MAP
    make_playlist() {
        local playlist=$1 second=$2 i
        {
            echo '#EXTM3U'
            echo '#EXT-X-VERSION:7'
            echo '#EXT-X-TARGETDURATION:6'
            echo '#EXT-X-MEDIA-SEQUENCE:0'
            echo '#EXT-X-PLAYLIST-TYPE:VOD'
            echo '#EXT-X-MAP:URI="init-a.mp4"'
            for i in 0 1 2 3 4; do
                echo '#EXTINF:6.000000,'
                echo "a-index${i}.m4s"
            done
            echo '#EXT-X-DISCONTINUITY'
            echo "#EXT-X-MAP:URI=\"init-${second}.mp4\""
            for i in 0 1 2 3 4; do
                echo '#EXTINF:6.000000,'
                echo "${second}-index${i}.m4s"
            done
            echo '#EXT-X-ENDLIST'
        } > "$playlist"
    }

    make_playlist h264-hevc-opus.m3u8 b
    make_playlist h264-hevc-audiochange.m3u8 c
)
