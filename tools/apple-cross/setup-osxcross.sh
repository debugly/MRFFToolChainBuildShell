#!/usr/bin/env bash
# 在 Linux runner 上准备 osxcross 工具链（Apple 平台交叉编译）。
#
# 工具链以 release asset 形式托管：解压即用，内含已删二进制的
# MacOSX SDK（只留头文件/.tbd）与 osxcross wrapper。
# iOS/tvOS SDK 不在包内，需另外提供（见 compile.sh 的 SDK 检测）：
#   - 把 iPhoneOS.sdk / AppleTVOS.sdk 放到 $APPLE_CROSS_SDK_DIR 下，或
#   - 设置 IPHONEOS_SDK_URL / APPLETVOS_SDK_URL 指向 SDK tar 包下载地址。
#
# 用法: setup-osxcross.sh [目标目录]
# 环境变量:
#   OSCROSS_URL     asset 下载地址（默认仓库 release osxcross-toolchain）
#   OSCROSS_SHA256  asset 的 sha256（默认与 26.1 包一致）
#   OSCROSS_TARBALL 本地 tar 包路径（设置后跳过下载，本地验证用）
set -euo pipefail

DEST="${1:-${RUNNER_TEMP:-/tmp}/osxcross}"
# TODO: asset 尚未上传，上传后确认 release tag 与文件名与此处一致。
OSCROSS_URL="${OSCROSS_URL:-https://github.com/debugly/MRFFToolChainBuildShell/releases/download/osxcross-toolchain/osxcross-macosx26.1-ubuntu24.04-x86_64.tar.xz}"
OSCROSS_SHA256="${OSCROSS_SHA256:-c2681702b1a9eedb5e030f96858d787b54c2b0f3a02e69b60a1953ecf178d8b9}"

if [[ -x "$DEST/bin/arm64-apple-darwin25.1-clang" ]] || ls "$DEST"/bin/arm64-apple-darwin*-clang >/dev/null 2>&1; then
    echo "osxcross already present at $DEST"
else
    mkdir -p "$DEST"
    TARBALL="${OSCROSS_TARBALL:-$DEST/osxcross.tar.xz}"
    if [[ -z "${OSCROSS_TARBALL:-}" ]]; then
        echo "downloading $OSCROSS_URL"
        curl --fail --location --retry 3 --retry-delay 5 \
             --proto '=https' --proto-redir '=https' \
             --output "$TARBALL" "$OSCROSS_URL"
    fi
    echo "$OSCROSS_SHA256  $TARBALL" | sha256sum -c -
    tar -xJf "$TARBALL" -C "$DEST" --strip-components=1 2>/dev/null \
        || tar -xJf "$TARBALL" -C "$DEST"
    # asset 包内顶层可能是 target/，统一摊平到 $DEST/bin
    if [[ ! -d "$DEST/bin" && -d "$DEST/target/bin" ]]; then
        mv "$DEST/target"/* "$DEST/" && rmdir "$DEST/target"
    fi
fi

# clang/llvm 无版本号命令名（apt 装的是 llvm-ranlib-18 这类）
for d in /usr/lib/llvm-*/bin; do
    [[ -d "$d" ]] && export PATH="$d:$PATH"
done
export PATH="$DEST/bin:$PATH"

# iOS/tvOS SDK：有下载地址就拉，没有就留给 compile.sh 报错
SDK_DIR="${APPLE_CROSS_SDK_DIR:-$DEST/sdks}"
mkdir -p "$SDK_DIR"
fetch_sdk() { # $1=名称 $2=url
    local name="$1" url="$2"
    [[ -n "$url" ]] || return 0
    [[ -d "$SDK_DIR/$name.sdk" ]] && return 0
    echo "downloading $name SDK from $url"
    curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' \
         --output "$SDK_DIR/$name.tar.xz" "$url"
    tar -xJf "$SDK_DIR/$name.tar.xz" -C "$SDK_DIR"
}
fetch_sdk iPhoneOS "${IPHONEOS_SDK_URL:-}"
fetch_sdk AppleTVOS "${APPLETVOS_SDK_URL:-}"
fetch_sdk iPhoneSimulator "${IPHONESIMULATOR_SDK_URL:-}"
fetch_sdk AppleTVSimulator "${APPLETVSIMULATOR_SDK_URL:-}"

export OSCROSS_HOME="$DEST"
export APPLE_CROSS_SDK_DIR="$SDK_DIR"
if [[ -n "${GITHUB_ENV:-}" ]]; then
    {
        echo "OSCROSS_HOME=$DEST"
        echo "APPLE_CROSS_SDK_DIR=$SDK_DIR"
    } >> "$GITHUB_ENV"
fi
if [[ -n "${GITHUB_PATH:-}" ]]; then
    echo "$DEST/bin" >> "$GITHUB_PATH"
    for d in /usr/lib/llvm-*/bin; do [[ -d "$d" ]] && echo "$d" >> "$GITHUB_PATH"; done
fi

ls "$DEST"/bin/*-apple-darwin*-clang
echo "osxcross ready: $DEST (SDK dir: $SDK_DIR)"
