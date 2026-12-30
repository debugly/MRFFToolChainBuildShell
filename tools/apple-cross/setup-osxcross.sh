#!/usr/bin/env bash
# 在 Linux runner 上准备 osxcross 工具链 + 指定平台的 Apple SDK。
#
# 工具链与 SDK 都以 release asset 形式托管（release: mrcross-toolchain，
# 三平台工具链汇总 release；旧 release osxcross-toolchain 保留不删）：
#   - 纯工具链包 osxcross-toolchain-ubuntu24.04-x86_64.tar.xz（osxcross
#     wrapper + toolchain.cmake，不含任何 SDK，约 177KB）
#   - 平台 SDK（已删 .a/.dylib/man，只留头文件/.tbd），三套版本可选：
#       默认 26.1:               macos-sdk-26.1 / ios-sdk-26.1 / tvos-sdk-26.1
#       15.2/18.2（Xcode 16.2）: macos-sdk-15.2 / ios-sdk-18.2 / tvos-sdk-18.2
#       27.2:                    macos-sdk-27.2 / ios-sdk-27.2 / tvos-sdk-27.2
#     macos 包内 MacOSX.sdk；ios 包内 iPhoneOS+iPhoneSimulator；
#     tvos 包内 AppleTVOS+AppleTVSimulator。每个 job 只下自己平台的。
#
# 用法: setup-osxcross.sh [ios|macos|tvos] [26.1|15.2/18.2|27.2] [目标目录]
#       （不带平台参数时只装工具链，兼容旧调用；平台也可由
#         APPLE_CROSS_PLATFORM、SDK 版本也可由 APPLE_SDK_VERSION 指定）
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
SDK_VERSION="${APPLE_SDK_VERSION:-26.1}"
DEST=""
for arg in "$@"; do
    case "$arg" in
        ios|macos|tvos) PLATFORM="$arg" ;;
        26.1|15.2/18.2|27.2) SDK_VERSION="$arg" ;;
        *) DEST="$arg" ;;
    esac
done
case "$SDK_VERSION" in
    26.1|15.2/18.2|27.2) ;;
    *) echo "ERROR: unsupported APPLE_SDK_VERSION '$SDK_VERSION' (expect 26.1, 15.2/18.2 or 27.2)" >&2; exit 1 ;;
esac
DEST="${DEST:-${RUNNER_TEMP:-/tmp}/osxcross}"

RELEASE_BASE="https://github.com/debugly/MRFFToolChainBuildShell/releases/download/mrcross-toolchain"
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

sdk_spec() { # $1=platform $2=sdk_version -> "文件名 sha256 校验用.sdk目录"
    case "$2:$1" in
        15.2/18.2:macos) echo "macos-sdk-15.2.tar.xz 34ce418847cdd139de05834bed82ace903fd561affc3f781697b9bf8615c7f5a MacOSX.sdk" ;;
        15.2/18.2:ios)   echo "ios-sdk-18.2.tar.xz 49e70314a56772444ec0b603e8d2353888ee051402f4a99504c371314739c547 iPhoneOS.sdk" ;;
        15.2/18.2:tvos)  echo "tvos-sdk-18.2.tar.xz ea8cb2699b75e5b2ceee2c0f633a905a96141773fcf52020ac88ff86977f72fa AppleTVOS.sdk" ;;
        26.1:macos) echo "macos-sdk-26.1.tar.xz 8b1fef718e287494b5419c0192bac20ddcd249fc893507ecaddd43f0fb3c2079 MacOSX.sdk" ;;
        26.1:ios)   echo "ios-sdk-26.1.tar.xz 359fab2489b0be761fe065db9ff1a67ad3b5b92b0504a0d6d96ae741d6869e1d iPhoneOS.sdk" ;;
        26.1:tvos)  echo "tvos-sdk-26.1.tar.xz 6c4be1af5146cc73566dbc175e5d89ad272fda3350a2e0cbc4717b93e0232cec AppleTVOS.sdk" ;;
        27.2:macos) echo "macos-sdk-27.2.tar.xz 8e1fb68b4cf933b0b8f80146f936a7ef2f43cb5c2b9a40275a8bfbaea2acb98b MacOSX.sdk" ;;
        27.2:ios)   echo "ios-sdk-27.2.tar.xz 6cfea112cb72ef669a805cee14aa7d53073e80ecaa90d0115076be2b7e7b8e4f iPhoneOS.sdk" ;;
        27.2:tvos)  echo "tvos-sdk-27.2.tar.xz 20aa533b051fac19a86d4e8ae7c6f9351eb23e3f6956046bc640f45de8ce5cd5 AppleTVOS.sdk" ;;
    esac
}

if [[ -n "$PLATFORM" ]]; then
    read -r sdk_file sdk_sha sdk_probe <<<"$(sdk_spec "$PLATFORM" "$SDK_VERSION")"
    upper=$(echo "$PLATFORM" | tr '[:lower:]' '[:upper:]')
    url_var="${upper}_SDK_URL"; sha_var="${upper}_SDK_SHA256"; tar_var="${upper}_SDK_TARBALL"
    sdk_url="${!url_var:-$SDK_BASE_URL/$sdk_file}"
    sdk_sha="${!sha_var:-$sdk_sha}"
    marker="$SDK_DIR/.sdk-version-$PLATFORM"
    if [[ -d "$SDK_DIR/$sdk_probe/usr/include" && "$(cat "$marker" 2>/dev/null)" == "$SDK_VERSION" ]]; then
        echo "$PLATFORM SDK $SDK_VERSION already present at $SDK_DIR/$sdk_probe"
    else
        if [[ -d "$SDK_DIR/$sdk_probe" ]]; then
            echo "removing previous $PLATFORM SDK (want $SDK_VERSION)"
            rm -rf "$SDK_DIR"/*.sdk
        fi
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
        echo "$SDK_VERSION" > "$marker"
    fi
    # 27.2 SDK 的 .tbd targets 含 arm64e.x1-* 架构，旧 ld64.lld
    # （CI apt 的 clang/lld 18）不认识，链接时报 malformed file /
    # unknown architecture。剥掉该 token 即可：没有只含 x1 的 targets
    # 列表，arm64e 条目保留，符号不受影响。幂等：已补丁（或旧版 SDK
    # 无此 token）时 grep 无命中直接跳过。
    if grep -rlq --include='*.tbd' 'arm64e\.x1' "$SDK_DIR" 2>/dev/null; then
        echo "patching .tbd files: removing arm64e.x1 targets for older ld64.lld"
        grep -rlZ --include='*.tbd' 'arm64e\.x1' "$SDK_DIR" | python3 -c '
import os, re, stat, sys
pat1 = re.compile(r",\s*arm64e\.x1-[a-z]+")
pat2 = re.compile(r"arm64e\.x1-[a-z]+,\s*")
pat3 = re.compile(r"arm64e\.x1-[a-z]+")
paths = [p for p in sys.stdin.buffer.read().split(b"\0") if p]
for raw in paths:
    path = raw.decode()
    with open(path, "rb") as fh:
        text = fh.read().decode("utf-8", "surrogateescape")
    text = pat3.sub("", pat2.sub("", pat1.sub("", text)))
    # SDK 包内 .tbd 多为只读权限（444），回写前先加 owner 写权限
    os.chmod(path, os.stat(path).st_mode | stat.S_IWUSR)
    with open(path, "w", encoding="utf-8", errors="surrogateescape") as fh:
        fh.write(text)
print(f"patched {len(paths)} .tbd files")
'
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
echo "osxcross ready: $DEST (platform: ${PLATFORM:-none}, SDK version: $SDK_VERSION, SDK dir: $SDK_DIR)"
ls "$SDK_DIR" 2>/dev/null || true
