#!/usr/bin/env bash
# 下载瘦身版 Android NDK r27c（release asset）并设置 ANDROID_NDK_HOME。
# 替代 nttld/setup-ndk 每次现下完整 NDK（634MB zip / 2.0GB 解压）：
# slim 包 93MB / 436MB 解压，只保留编译必需（四 arch sysroot、clang/lld/
# llvm 工具、compiler-rt/libc++、prebuilt make、CHANGELOG/source.properties）。
# 用法: bash tools/setup-android-ndk.sh [dest]
set -euo pipefail

NDK_VERSION="r27c"
ASSET="android-ndk-r27c-linux-slim.tar.xz"
SHA256="3370c0c1a972ed2d6151b0b8b3b85d9b75d08c84b806ddf17f15c3bed4d0f340"
URL="${ANDROID_NDK_SLIM_URL:-https://github.com/debugly/MRFFToolChainBuildShell/releases/download/android-ndk-r27c/$ASSET}"
DEST="${1:-${RUNNER_TEMP:-/tmp}/android-ndk}"
NDK_HOME="$DEST/android-ndk-$NDK_VERSION"

if [[ -x "$NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" ]]; then
    echo "slim NDK already present at $NDK_HOME"
else
    mkdir -p "$DEST"
    TARBALL="${ANDROID_NDK_SLIM_TARBALL:-$DEST/$ASSET}"
    if [[ -z "${ANDROID_NDK_SLIM_TARBALL:-}" ]]; then
        echo "downloading slim NDK: $URL"
        curl --fail --location --retry 3 --retry-delay 5 \
             --proto '=https' --proto-redir '=https' \
             --output "$TARBALL" "$URL"
    fi
    echo "$SHA256  $TARBALL" | sha256sum -c -
    tar -xJf "$TARBALL" -C "$DEST"
fi

export ANDROID_NDK_HOME="$NDK_HOME"
export ANDROID_NDK_ROOT="$NDK_HOME"
if [[ -n "${GITHUB_ENV:-}" ]]; then
    {
        echo "ANDROID_NDK_HOME=$NDK_HOME"
        echo "ANDROID_NDK_ROOT=$NDK_HOME"
    } >> "$GITHUB_ENV"
fi
if [[ -n "${GITHUB_PATH:-}" ]]; then
    echo "$NDK_HOME/toolchains/llvm/prebuilt/linux-x86_64/bin" >> "$GITHUB_PATH"
fi
echo "ANDROID_NDK_HOME=$NDK_HOME"
grep -m 1 '^## r' "$NDK_HOME/CHANGELOG.md" || true
