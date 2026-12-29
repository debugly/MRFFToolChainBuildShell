#!/usr/bin/env bash
# 在 Linux runner 上准备 osxcross 工具链 + 指定平台的 Apple SDK。
#
# 工具链与 SDK 都以 release asset 形式托管（release: osxcross-toolchain）：
#   - 纯工具链包 osxcross-toolchain-ubuntu24.04-x86_64.tar.xz（osxcross
#     wrapper + toolchain.cmake，不含任何 SDK，约 177KB；旧包
#     osxcross-macosx26.1-ubuntu24.04-x86_64.tar.xz 含社区 SDK，保留不删，
#     可用 OSCROSS_URL/OSCROSS_SHA256 切回）
#   - 平台 SDK（Xcode 16.2 抽取，已删 .a/.dylib/man，只留头文件/.tbd）：
#       macos -> sdk-macos-15.2.tar.xz  (MacOSX.sdk)
#       ios   -> sdk-ios-18.2.tar.xz    (iPhoneOS.sdk + iPhoneSimulator.sdk)
#       tvos  -> sdk-tvos-18.2.tar.xz   (AppleTVOS.sdk + AppleTVSimulator.sdk)
# 每个 job 只下载自己平台的 SDK。
#
# 用法: setup-osxcross.sh [ios|macos|tvos] [目标目录]
#       （不带平台参数时只装工具链，兼容旧调用；平台也可由
#         APPLE_CROSS_PLATFORM 环境变量指定）
# 环境变量:
#   OSCROSS_URL       工具链 asset 下载地址
#   OSCROSS_SHA256    工具链 asset 的 sha256
#   OSCROSS_TARBALL   本地工具链 tar 包路径（设置后跳过下载，本地验证用）
#   SDK_BASE_URL      SDK asset 所在目录 URL（默认同一 release）
#   <PLAT>_SDK_URL    覆盖某平台 SDK 下载地址（如 MACOS_SDK_URL）
#   <PLAT>_SDK_SHA256 覆盖某平台 SDK 的 sha256（自定义 URL 时建议同时设置）
#   <PLAT>_SDK_TARBALL 本地 SDK tar 包路径（设置后跳过下载，本地验证用）
set -euo pipefail

PLATFORM="${APPLE_CROSS_PLATFORM:-}"
DEST=""
for arg in "$@"; do
    case "$arg" in
        ios|macos|tvos) PLATFORM="$arg" ;;
        *) DEST="$arg" ;;
    esac
done
DEST="${DEST:-${RUNNER_TEMP:-/tmp}/osxcross}"

RELEASE_BASE="https://github.com/debugly/MRFFToolChainBuildShell/releases/download/osxcross-toolchain"
OSCROSS_URL="${OSCROSS_URL:-$RELEASE_BASE/osxcross-toolchain-ubuntu24.04-x86_64.tar.xz}"
OSCROSS_SHA256="${OSCROSS_SHA256:-e21e413a392ce639e0bf8f649313a2e5c205e1aaa0be2d43961674a90e7bb91d}"
SDK_BASE_URL="${SDK_BASE_URL:-$RELEASE_BASE}"

if ls "$DEST"/bin/arm64-apple-darwin*-clang >/dev/null 2>&1; then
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

# ---- 平台 SDK：只下载本 job 平台的那一个 ----
SDK_DIR="${APPLE_CROSS_SDK_DIR:-$DEST/sdks}"
mkdir -p "$SDK_DIR"

sdk_spec() { # $1=platform -> "文件名 sha256 校验用.sdk目录"
    case "$1" in
        macos) echo "sdk-macos-15.2.tar.xz 34ce418847cdd139de05834bed82ace903fd561affc3f781697b9bf8615c7f5a MacOSX.sdk" ;;
        ios)   echo "sdk-ios-18.2.tar.xz 49e70314a56772444ec0b603e8d2353888ee051402f4a99504c371314739c547 iPhoneOS.sdk" ;;
        tvos)  echo "sdk-tvos-18.2.tar.xz ea8cb2699b75e5b2ceee2c0f633a905a96141773fcf52020ac88ff86977f72fa AppleTVOS.sdk" ;;
    esac
}

if [[ -n "$PLATFORM" ]]; then
    read -r sdk_file sdk_sha sdk_probe <<<"$(sdk_spec "$PLATFORM")"
    upper=$(echo "$PLATFORM" | tr '[:lower:]' '[:upper:]')
    url_var="${upper}_SDK_URL"; sha_var="${upper}_SDK_SHA256"; tar_var="${upper}_SDK_TARBALL"
    sdk_url="${!url_var:-$SDK_BASE_URL/$sdk_file}"
    sdk_sha="${!sha_var:-$sdk_sha}"
    if [[ -d "$SDK_DIR/$sdk_probe/usr/include" ]]; then
        echo "$PLATFORM SDK already present at $SDK_DIR/$sdk_probe"
    else
        sdk_tarball="${!tar_var:-$SDK_DIR/$sdk_file}"
        if [[ -z "${!tar_var:-}" ]]; then
            echo "downloading $PLATFORM SDK: $sdk_url"
            curl --fail --location --retry 3 --retry-delay 5 \
                 --proto '=https' --proto-redir '=https' \
                 --output "$sdk_tarball" "$sdk_url"
        fi
        echo "$sdk_sha  $sdk_tarball" | sha256sum -c -
        tar -xJf "$sdk_tarball" -C "$SDK_DIR" 2>/dev/null
        [[ -d "$SDK_DIR/$sdk_probe/usr/include" ]] || {
            echo "ERROR: $sdk_probe not found after extracting $sdk_file" >&2; exit 1; }
    fi
    # 链接到 osxcross wrapper 期望的 $DEST/SDK/ 位置（wrapper 按相对路径找 SDK）
    mkdir -p "$DEST/SDK"
    for sdk in "$SDK_DIR"/*.sdk; do
        [[ -d "$sdk" ]] && ln -sfn "$sdk" "$DEST/SDK/$(basename "$sdk")"
    done
fi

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
echo "osxcross ready: $DEST (platform: ${PLATFORM:-none}, SDK dir: $SDK_DIR)"
ls "$SDK_DIR" 2>/dev/null || true
