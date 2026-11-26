#!/usr/bin/env bash
# Generate four 20-second timelines with exactly one unmatched track boundary.
set -eu
ffmpeg=$1
out=$2
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$ffmpeg" -hide_banner -loglevel error -y -f lavfi \
    -i 'testsrc=size=320x180:rate=60:duration=20' \
    -vf 'format=yuv420p,scale=3840:2160:flags=neighbor' \
    -c:v libx264 -preset ultrafast -crf 28 -threads 4 -g 60 -bf 0 "$tmp/video-20.mp4"
"$ffmpeg" -hide_banner -loglevel error -y -i "$tmp/video-20.mp4" \
    -frames:v 600 -c:v copy "$tmp/video-10.mp4"

sample() {
    local name=$1 video_start=$2 video_length=$3 audio_start=$4 audio_length=$5
    local audio_filter=null
    if (( audio_start )); then
        # Delayed AAC carries one priming packet before its first audible sample.
        # Drop that packet so the MP4 edit and the first packet both start at 10 s.
        audio_filter='noise=drop=lt(pts\,480000)'
    fi
    "$ffmpeg" -hide_banner -loglevel error -y \
        -itsoffset "$video_start" -i "$tmp/video-$video_length.mp4" \
        -itsoffset "$audio_start" -f lavfi -i "sine=frequency=880:sample_rate=48000:duration=$audio_length" \
        -map 0:v:0 -map 1:a:0 -c:v copy -c:a aac -b:a 96k -bsf:a "$audio_filter" \
        -movflags +faststart "$tmp/$name.mp4"
    mv "$tmp/$name.mp4" "$out/$name.mp4"
}

sample audio-start-late  0 20 10 10
sample audio-start-early 10 10 0 20
sample audio-end-early   0 20  0 10
sample audio-end-late    0 10  0 20
