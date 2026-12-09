#!/usr/bin/env bash
set -euo pipefail

output_dir=${1:?Usage: generate-codec-samples.sh OUTPUT_DIR}
mkdir -p "$output_dir"
tmp=$(mktemp -d "$output_dir/.codec-samples.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# Keep both samples video-only and use the same moving source for comparison.
ffmpeg -hide_banner -loglevel error -f lavfi -i 'testsrc2=size=320x192:rate=24:duration=2' \
    -pix_fmt yuv420p "$tmp/source.y4m"

echo 'Generating H.266 / VVC MP4 with VVenC'
# Use all-intra encoding so decode and presentation timestamps follow packet order.
vvencapp -i "$tmp/source.y4m" -o "$tmp/h266.266" --preset faster --qp 28 \
    --intraperiod 1 --refreshtype idr --additional GOPSize=1
ffmpeg -hide_banner -loglevel error -framerate 24 -f vvc -i "$tmp/h266.266" \
    -c:v copy -bsf:v 'setts=ts=N*DURATION' -tag:v vvc1 -movflags +faststart "$tmp/test_h266.mp4"
ffmpeg -hide_banner -loglevel error -xerror -i "$tmp/test_h266.mp4" -f null -

echo 'Generating AV2 IVF with AVM'
avmenc --ivf --passes=1 --end-usage=q --qp=160 --cpu-used=6 --threads=4 \
    -o "$tmp/test_av2.ivf" "$tmp/source.y4m"
avmdec --noblit --summary "$tmp/test_av2.ivf"

mv "$tmp/test_h266.mp4" "$tmp/test_av2.ivf" "$output_dir/"
