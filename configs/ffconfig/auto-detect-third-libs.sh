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

# https://ffmpeg.org/doxygen/4.1/md_LICENSE.html
# https://www.openssl.org/source/license.html

# pkg-config --variable pc_path pkg-config
# pkg-config --libs dav1d
# pkg-config --cflags --libs libbluray


THIRD_CFG_FLAGS=

echo "----------------------"

pkg-config --libs x264 --silence-errors >/dev/null && enable_x264=1

if [[ $enable_x264 ]];then
    echo "[✅] --enable-libx264 : $(pkg-config --modversion x264)"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-gpl --enable-libx264 --enable-encoder=libx264"
else
    echo "[❌] --disable-libx264"
fi

echo "----------------------"

pkg-config --libs x265 --silence-errors >/dev/null && enable_x265=1

if [[ $enable_x265 ]];then
    echo "[✅] --enable-libx265 : $(pkg-config --modversion x265)"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-gpl --enable-libx265 --enable-encoder=libx265"
else
    echo "[❌] --disable-libx265"
fi

# echo "----------------------"

# pkg-config --libs fdk-aac --silence-errors >/dev/null && enable_aac=1

# if [[ $enable_aac ]];then
#     echo "[✅] --enable-libfdk-aac : $(pkg-config --modversion fdk-aac)"
#     THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-nonfree --enable-libfdk-aac"
# else
#     echo "[❌] --disable-libfdk-aac"
# fi

# echo "----------------------"

# pkg-config --libs mp3lame --silence-errors >/dev/null && enable_lame=1

# if [[ $enable_lame ]];then
#     echo "[✅] --enable-libmp3lame : $(pkg-config --modversion mp3lame)"
#     THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-gpl --enable-libmp3lame"
# else
#     echo "[❌] --disable-libmp3lame"
# fi


# Function to compare two version numbers
# Returns:
#   1 if v1 == v2 or if v1 > v2
#   0 if v1 < v2
gt_or_equal() {
    local v1=$1
    local v2=$2
    local IFS=.
    # 将版本字符串按 "." 分割成数组
    # 例如 "7..1" 会变成 (7 "" 1)
    local v1_parts=($v1) v2_parts=($v2)
    local i

    # 确定两个版本号数组中的最大长度
    local len_v1=${#v1_parts[@]}
    local len_v2=${#v2_parts[@]}
    local max_len=$((len_v1 > len_v2 ? len_v1 : len_v2))

    for ((i=0; i<$max_len; i++)); do
        # 获取版本号的对应部分，如果部分缺失或为空字符串，则默认为 "0"
        local p1_val=${v1_parts[i]:-0}
        local p2_val=${v2_parts[i]:-0}

        # 进一步确保 p1_val 和 p2_val 是纯数字；如果不是，则视为 0
        # 这能处理像 "7.a.1" 这样包含非数字部分的情况
        if ! [[ "$p1_val" =~ ^[0-9]+$ ]]; then
            p1_val=0
        fi
        if ! [[ "$p2_val" =~ ^[0-9]+$ ]]; then
            p2_val=0
        fi

        # 进行数字比较
        # 使用 10# 前缀确保按十进制处理 (例如 "08" 被视为 8 而不是八进制)
        if ((10#$p1_val > 10#$p2_val)); then
            echo 1 # v1 > v2
            return 0
        fi
        if ((10#$p1_val < 10#$p2_val)); then
            echo # v1 < v2
            return 0
        fi
    done

    echo 1 # v1 == v2 (所有部分都相等)
    return 0
}

has_feature() {
    local feature=$1
    if (cd "$MR_BUILD_SOURCE" && ./configure --help) | grep -F -- "$feature" >/dev/null; then
        echo 1
    else
        echo 0
    fi
}

echo "----------------------"

pkg-config --libs opus --silence-errors >/dev/null && enable_opus=1

if [[ $enable_opus ]];then
    echo "[✅] --enable-libopus : $(pkg-config --modversion opus)"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libopus --enable-decoder=opus"
else
    echo "[❌] --disable-libopus --disable-decoder=opus"
fi

echo "----------------------"

# FFmpeg 4.2 支持AV1、AVS2等格式
# dav1d由VideoLAN，VLC和FFmpeg联合开发，项目由AOM联盟赞助，和libaom相比，dav1d性能普遍提升100%，最高提升400%

result=$(gt_or_equal "$GIT_REPO_VERSION" "4.2")
if [[ $result ]]; then
    
    pkg-config --libs dav1d --silence-errors >/dev/null && enable_dav1d=1

    if [[ $enable_dav1d ]];then
        echo "[✅] --enable-libdav1d : $(pkg-config --modversion dav1d)"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libdav1d --enable-decoder=libdav1d"
    else
        echo "[❌] --disable-libdav1d --disable-decoder=libdav1d"
    fi
    echo "----------------------"
fi

can_link_dav2d() (
    local pkg_flags probe_dir
    local -a cc target_flags dav2d_flags

    pkg_flags=$(pkg-config --static --cflags --libs dav2d 2>/dev/null) || return 1
    read -r -a cc <<< "${MR_TRIPLE_CC:-$MR_CC}"
    read -r -a target_flags <<< "$MR_DEFAULT_CFLAGS"
    read -r -a dav2d_flags <<< "$pkg_flags"
    if [[ "$MR_PLAT" == ohos ]]; then
        target_flags+=(-fuse-ld=lld)
    fi

    probe_dir=$(mktemp -d "${TMPDIR:-/tmp}/ffmpeg-dav2d.XXXXXX") || return 1
    trap 'rm -rf "$probe_dir"' EXIT
    "${cc[@]}" "${target_flags[@]}" -x c - -x none "${dav2d_flags[@]}" \
        -o "$probe_dir/check" >/dev/null 2>&1 <<'EOF'
#include <dav2d/dav2d.h>
#if DAV2D_API_VERSION_MAJOR != 1
#error Unsupported dav2d API
#endif
int main(void) {
    return dav2d_get_decode_error_data_props(0, 0);
}
EOF
)

enable_dav2d=
if [[ $(has_feature "--enable-libdav2d") == 1 ]]; then
    if can_link_dav2d; then
        enable_dav2d=1
        echo "[✅] --enable-libdav2d : $(pkg-config --modversion dav2d)"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libdav2d --enable-decoder=libdav2d"
    else
        enable_dav2d=0
        echo "[❌] --disable-libdav2d: no compatible target dav2d library found"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-libdav2d --disable-decoder=libdav2d"
    fi
    echo "----------------------"
fi

dav2d_config_matches() {
    [[ -z "$enable_dav2d" ]] ||
        grep -qx "#define CONFIG_LIBDAV2D_DECODER $enable_dav2d" config_components.h
}

#从FFmpeg7.1.1开始支持硬解av1，苹果需要M3芯片
result=$(gt_or_equal "$GIT_REPO_VERSION" "7.1.1")
if [[ $result ]]; then
    echo "[✅] --enable hw av1 decoder"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-decoder=av1"
else
    echo "[❌] --disable hw av1 decoder"
fi

echo "----------------------"

# 从6开始支持的 smb2 协议
result=$(gt_or_equal "$GIT_REPO_VERSION" "6")
if [[ $result ]]; then
    pkg-config --libs libsmb2 --silence-errors >/dev/null && enable_smb2=1

    if [[ $enable_smb2 ]];then
        echo "[✅] --enable-libsmb2 : $(pkg-config --modversion libsmb2)"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libsmb2 --enable-protocol=libsmb2"
    else
        echo "[❌] --disable-libsmb2 --disable-protocol=libsmb2"
    fi

    echo "----------------------"

    echo "[✅] --enable-parser=av3a"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-parser=av3a --enable-demuxer=av3a"
    echo "----------------------"
fi

pkg-config --libs libbluray --silence-errors >/dev/null && enable_bluray=1

if [[ $enable_bluray ]];then
    echo "[✅] --enable-libbluray : $(pkg-config --modversion libbluray)"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libbluray --enable-protocol=bluray"
else
    echo "[❌] --disable-libbluray --disable-protocol=bluray"
fi

echo "----------------------"

is_gpl=0
enable_udfread=
result=$(gt_or_equal "$GIT_REPO_VERSION" "7.1.1")
if [[ $(has_feature "--enable-libudfread") == 1 ]]; then
    if pkg-config --exists "libudfread >= 1.1.2"; then
        enable_udfread=1
        echo "[✅] --enable-libudfread --enable-demuxer=fsdvdvideo : $(pkg-config --modversion libudfread)"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libudfread --enable-demuxer=fsdvdvideo"
    else
        echo "[❌] fsdvdvideo requires libudfread >= 1.1.2"
    fi
    echo "----------------------"
elif [[ $result ]]; then
    pkg-config --libs dvdread --silence-errors >/dev/null && enable_dvdread=1
    pkg-config --libs dvdnav --silence-errors >/dev/null && enable_dvdnav=1
    if [[ $enable_dvdread && $enable_dvdnav ]];then
        echo "[✅] --enable-demuxer=dvdvideo --enable-gpl --enable-libdvdread : $(pkg-config --modversion dvdread)"
        #libdvdread is gpl and --enable-gpl is not specified.
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libdvdread --enable-libdvdnav --enable-demuxer=dvdvideo --enable-gpl"
        is_gpl=1
    else
        echo "[❌] --disable-dvdvideo"
    fi
    echo "----------------------"
else
    dvd_feature=$(has_feature "libdvdread")
    if [[ $dvd_feature ]]; then
        pkg-config --libs dvdread --silence-errors >/dev/null && enable_dvdread=1
        if [[ $enable_dvdread ]];then
            echo "[✅] --enable-libdvdread : $(pkg-config --modversion dvdread)"
            THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libdvdread --enable-protocol=dvd"
            is_gpl=1
        else
            echo "[❌] --disable-dvd protocol"
        fi
        echo "----------------------"
    fi
fi

# use pkg-config fix ff4.0--ijk0.8.8--20210426--001 use openssl 1_1_1m occur can't find openssl error.
pkg-config --libs openssl --silence-errors >/dev/null && enable_openssl=1

if [[ $enable_openssl ]];then
    echo "[✅] --enable-openssl : $(pkg-config --modversion openssl)"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-openssl"
    if [[ $is_gpl -eq 1 ]]; then
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-nonfree"
    fi
else
    echo "[❌] --disable-openssl"
fi

echo "----------------------"

result=$(gt_or_equal "$GIT_REPO_VERSION" "5")
if [[ $result ]]; then
    pkg-config --libs uavs3d --silence-errors >/dev/null && enable_uavs3d=1

    if [[ $enable_uavs3d ]];then
        echo "[✅] --enable-libuavs3d : $(pkg-config --modversion uavs3d)"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libuavs3d --enable-decoder=libuavs3d"
    else
        echo "[❌] --disable-libuavs3d --disable-decoder=libuavs3d"
    fi

    echo "----------------------"
fi

pkg-config --libs libxml-2.0 --silence-errors >/dev/null && enable_xml2=1

if [[ $enable_xml2 ]];then
    echo "[✅] --enable-libxml2 : $(pkg-config --modversion libxml-2.0)"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-demuxer=dash --enable-libxml2"
else
    echo "[❌] --disable-demuxer=dash --disable-libxml2"
fi

echo "----------------------"

result=$(gt_or_equal "$GIT_REPO_VERSION" "7")
if [[ $result && $MR_PLAT != 'android' ]]; then
    enable_webp=
    pkg-config --libs libwebp --silence-errors >/dev/null && enable_webp=1
    if [[ $enable_webp ]];then
        echo "[✅] --enable-libwebp --enable-decoder=webp : $(pkg-config --modversion libwebp)"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libwebp --enable-demuxer=webp --enable-decoder=libwebp"
    else
        echo "[❌] --disable-libwebp --disable-decoder=libwebp"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-libwebp --disable-demuxer=webp --disable-decoder=libwebp"
    fi
    echo "----------------------"
fi

result=$(gt_or_equal "$GIT_REPO_VERSION" "8")
if [[ ! $result ]]; then
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-postproc"
fi

# export PKG_CONFIG_LIBDIR=$PKG_CONFIG_LIBDIR:/opt/homebrew/Cellar/shaderc/2024.0/lib/pkgconfig:/opt/homebrew/Cellar/little-cms2/2.16/lib/pkgconfig
# pkg-config --libs libplacebo --silence-errors >/dev/null && enable_placebo=1

# if [[ $enable_placebo ]];then
#     echo "[✅] --enable-libplacebo"
#     THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-libplacebo"
# else
#     echo "[❌] --disable-libplacebo"
# fi
# echo "----------------------"

# pkg-config --libs avs3ad --silence-errors >/dev/null && enable_avs3ad=1

# if [[ $enable_avs3ad ]];then
#     echo "[✅] --enable-decoder=av3a"
#     THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-parser=av3a"
# else
#     echo "[❌] --disable-decoder=av3a"
# fi


# --------------------------------------------------------------
THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --pkg-config-flags=--static"
THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-static"
THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-shared"

THIRD_CFG_FLAGS="--prefix=$MR_BUILD_PREFIX $THIRD_CFG_FLAGS"

# Developer options (useful when working on FFmpeg itself):
# THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-stripping"

# x86_64, arm64
THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-pic"

if [[ "$MR_DEBUG" == "debug" ]]; then
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-optimizations"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-debug"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-small"
    #C_FLAGS="$C_FLAGS -D DEBUG_BLURAY=1"
else
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-optimizations"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-debug"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-small"
fi

##
THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --arch=$MR_FF_ARCH"
THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --target-os=$MR_TAGET_OS"

# for cross compile
if [[ $(uname -m) != "$MR_ARCH" || "$MR_FORCE_CROSS" ]]; then
    echo "[*] cross compile, on $(uname -m) compile $MR_PLAT $MR_ARCH."
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --sysroot=$MR_SYS_ROOT"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-cross-compile"
fi

# for apple paltform

case "$MR_PLAT" in
    ios|macos|tvos)
    # enable asm
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-neon"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-asm --enable-inline-asm"
    # enable videotoolbox hwaccel
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-videotoolbox"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-hwaccel=*_videotoolbox"
    if [[ "$MR_PLAT" == "macos" && "$MR_ARCH" == "x86_64" ]]; then
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-hwaccel=vp9_videotoolbox"
        echo "[❌] --disable-hwaccel=vp9_videotoolbox for macos x86_64,https://trac.ffmpeg.org/ticket/9599"
    fi
    # enable iconv
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-iconv"
    ;;
    android)
    # enable mediacodec hwaccel
    # FFmpeg exposes MediaCodec as decoders only (there is no *_mediacodec
    # hwaccel in libavcodec/hwaccels.h), so enable them all by glob, just like
    # the apple branch enables all *_videotoolbox hwaccels.
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-jni"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-mediacodec"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-decoder=*_mediacodec"
    # disable iconv
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-iconv"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-bzlib"
    if [[ "$MR_ARCH" == "armv7a" || "$MR_ARCH" == "arm64" ]]; then
        # enable asm
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-neon"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-asm --enable-inline-asm"
    else
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-neon"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-asm --disable-inline-asm"
    fi
    ;;
    ohos)
    # no mediacodec/jni on HarmonyOS; software decode only. musl: no iconv/bzlib.
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-iconv"
    THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-bzlib"
    if [[ "$MR_ARCH" == "arm64" ]]; then
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-neon"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --enable-asm --enable-inline-asm"
    else
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-neon"
        THIRD_CFG_FLAGS="$THIRD_CFG_FLAGS --disable-asm --disable-inline-asm"
    fi
    ;;
esac
