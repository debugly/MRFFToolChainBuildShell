#! /usr/bin/env bash

set -e
bash ./meson-compatible.sh "-Denable_tools=false -Denable_tests=false"
cp "$MR_BUILD_SOURCE/COPYING" "$MR_BUILD_PREFIX/include/dav2d/"
