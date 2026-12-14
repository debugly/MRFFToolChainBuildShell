#! /usr/bin/env bash
#
# Copyright (C) 2021 Matt Reach<qianlongxu@gmail.com>

# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#

# This script is based on projects below
# https://github.com/bilibili/ijkplayer

set -e

error_handler() {
    echo "An error occurred!"
    tail -n20 ${MR_BUILD_SOURCE}/ffbuild/config.log
}

trap 'error_handler' ERR

THIS_DIR=$(DIRNAME=$(dirname "$0"); cd "$DIRNAME"; pwd)
cd "$THIS_DIR"

# ffmpeg config options
source $MR_SHELL_CONFIGS_DIR/ffconfig/module-full.sh
source $MR_SHELL_CONFIGS_DIR/ffconfig/auto-detect-third-libs.sh

CFG_FLAGS=
CFG_FLAGS="$CFG_FLAGS $COMMON_FF_CFG_FLAGS"
CFG_FLAGS="$CFG_FLAGS $THIRD_CFG_FLAGS"

# HTTPS is part of the OHOS playback contract, not an optional host probe.
# Fail loudly rather than silently shipping an HTTP-only package.
if ! pkg-config --exists openssl; then
    echo "OpenSSL is required for OHOS HTTPS. Run: ./main.sh install -p ohos -l openssl3" >&2
    exit 1
fi
CFG_FLAGS="$CFG_FLAGS --enable-openssl --enable-protocol=https --enable-protocol=tls"

# OHCodec is opt-in in FFmpeg and the shared profile disables all decoders.
# Older FFmpeg versions do not expose this option; keep their OHOS builds usable.
if "$MR_BUILD_SOURCE/configure" --help | grep -- '--enable-ohcodec' >/dev/null; then
    CFG_FLAGS="$CFG_FLAGS --enable-ohcodec --enable-decoder=h264_oh --enable-decoder=hevc_oh --enable-encoder=h264_oh"
fi
# Native AAC avoids a nonfree external encoder; OHCodec provides H.264 without x264.
CFG_FLAGS="$CFG_FLAGS --enable-encoder=aac"

# HarmonyOS NEXT / OpenHarmony: use clang as linker driver via lld.
EXTRA_LDFLAGS="-fuse-ld=lld"
C_FLAGS="$C_FLAGS $MR_DEFAULT_CFLAGS"
LDFLAGS="$C_FLAGS $EXTRA_LDFLAGS"


echo "----------------------"
echo "[*] configure"

if [[ ! -d $MR_BUILD_SOURCE ]]; then
    echo ""
    echo "!! ERROR"
    echo "!! Can not find lib source: $MR_BUILD_SOURCE"
    echo "!! Run 'init-*.sh' first"
    echo ""
    exit 1
fi

cd $MR_BUILD_SOURCE

if [[ -f "./config.h" ]]; then
    echo 'reuse configure'
else
    echo
    echo "CC: $MR_TRIPLE_CC"
    echo "CFLAGS: $C_FLAGS"
    echo "LDFLAG:$LDFLAGS"
    echo "FF_CFG_FLAGS: $CFG_FLAGS"
    echo

    ./configure \
        $CFG_FLAGS \
        --cc=${MR_TRIPLE_CC} \
        --as="${MR_TRIPLE_CC} --target=${MR_TRIPLE} --sysroot=${MR_SYS_ROOT}" \
        --ld=${MR_TRIPLE_CC} \
        --ar=${MR_AR} \
        --nm=${MR_NM} \
        --strip=${MR_STRIP} \
        --ranlib=${MR_RANLIB} \
        --extra-cflags="$C_FLAGS" \
        --extra-cxxflags="$C_FLAGS" \
        --extra-ldflags="$LDFLAGS" \
        --pkg-config=${MR_PKG_CONFIG_EXECUTABLE}
fi

#----------------------
echo "----------------------"
echo "[*] compile"

# V=1
make V=1 -j$MR_HOST_NPROC >/dev/null

echo "----------------------"
echo "[*] install"

cp config.* $MR_BUILD_PREFIX
make install >/dev/null
mkdir -p $MR_BUILD_PREFIX/include/libffmpeg
cp -f config.h $MR_BUILD_PREFIX/include/libffmpeg/
[ -e config_components.h ] && cp -f config_components.h $MR_BUILD_PREFIX/include/libffmpeg/
# copy private header for ffmpeg-kit.
[ -e $MR_BUILD_SOURCE/libavutil/getenv_utf8.h ] && cp -f $MR_BUILD_SOURCE/libavutil/getenv_utf8.h $MR_BUILD_PREFIX/include/libavutil/
cp -f $MR_BUILD_SOURCE/libavutil/internal.h $MR_BUILD_PREFIX/include/libavutil/
cp -f $MR_BUILD_SOURCE/libavutil/libm.h $MR_BUILD_PREFIX/include/libavutil/
[ -e $MR_BUILD_SOURCE/libavutil/attributes_internal.h ] && cp -f $MR_BUILD_SOURCE/libavutil/attributes_internal.h $MR_BUILD_PREFIX/include/libavutil/
cp -f $MR_BUILD_SOURCE/libavcodec/mathops.h $MR_BUILD_PREFIX/include/libavcodec/

mkdir -p $MR_BUILD_PREFIX/include/libavcodec/x86/
cp -f $MR_BUILD_SOURCE/libavcodec/x86/mathops.h $MR_BUILD_PREFIX/include/libavcodec/x86/
mkdir -p $MR_BUILD_PREFIX/include/libavutil/x86/
cp -f $MR_BUILD_SOURCE/libavutil/x86/asm.h $MR_BUILD_PREFIX/include/libavutil/x86/

# FSPlayer's ijkhls.c uses private headers that vary by FFmpeg version.
for header in http.h hls_sample_encryption.h; do
    if [[ -f "$MR_BUILD_SOURCE/libavformat/$header" ]]; then
        cp -f "$MR_BUILD_SOURCE/libavformat/$header" "$MR_BUILD_PREFIX/include/libavformat/"
    fi
done
