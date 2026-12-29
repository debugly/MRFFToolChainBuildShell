#!/usr/bin/env bash
# Linux 上用 osxcross 交叉编译单个 Apple 平台的 lib，产出与 onestep
# 相同命名的 dist zip（build/dist/<lib>-<plat>-universal-<ver>.zip），
# 供 publish job 汇总。ios/tvos 另外产出 universal-simulator zip。
#
# 用法: compile.sh <lib> <ios|macos|tvos>
# 前置: 先跑 setup-osxcross.sh（或设置 OSCROSS_HOME 指向已解压工具链）。
#
# 构建方式按 lib 自动选择:
#   meson      dav1d/dav2d 等（meson cross file）
#   configure  ffmpeg 系列等 autotools（CC/CXX/AR 指向 osxcross wrapper）
#   cmake      其余带 CMakeLists.txt 的（CMAKE_SYSTEM_NAME=Darwin）
# 外部依赖（opus/openssl 等预编译包）尚未接入 cross 流程，
# 需要依赖的 lib 会在 configure 阶段明确失败，不会静默产出残缺包。
set -euo pipefail

LIB="$1"
PLAT="$2"
ROOT_DIR="$PWD"
DIST_DIR="$ROOT_DIR/build/dist"
mkdir -p "$DIST_DIR"

OSCROSS_HOME="${OSCROSS_HOME:-${RUNNER_TEMP:-/tmp}/osxcross}"
SDK_DIR="${APPLE_CROSS_SDK_DIR:-$OSCROSS_HOME/sdks}"
export PATH="$OSCROSS_HOME/bin:$PATH"
for d in /usr/lib/llvm-*/bin; do [[ -d "$d" ]] && export PATH="$d:$PATH"; done

# ---- SDK 检测：缺 SDK 直接报错，不假装能编 ----
case "$PLAT" in
    macos)
        SDKROOT=$(ls -d "$OSCROSS_HOME"/SDK/MacOSX*.sdk 2>/dev/null | head -1)
        [[ -n "$SDKROOT" ]] || { echo "ERROR: MacOSX SDK not found in $OSCROSS_HOME/SDK" >&2; exit 1; }
        DEPLOY_FLAG="-mmacosx-version-min=10.14"
        ARCHS=(arm64 x86_64)
        SIM_ARCHS=()
        ;;
    ios|tvos)
        if [[ "$PLAT" == ios ]]; then
            SDK_NAME=iPhoneOS; SIM_SDK_NAME=iPhoneSimulator; DEPLOY_FLAG="-miphoneos-version-min=12.0"; SIM_FLAG="-mios-simulator-version-min=12.0"
        else
            SDK_NAME=AppleTVOS; SIM_SDK_NAME=AppleTVSimulator; DEPLOY_FLAG="-mappletvos-version-min=12.0"; SIM_FLAG="-mtvos-simulator-version-min=12.0"
        fi
        SDKROOT="${SDK_DIR}/${SDK_NAME}.sdk"
        if [[ ! -d "$SDKROOT/usr/include" ]]; then
            echo "ERROR: $SDK_NAME SDK missing for linux-cross $PLAT build." >&2
            echo "Provide it by placing ${SDK_NAME}.sdk under $SDK_DIR" >&2
            echo "or setting ${SDK_NAME^^}_SDK_URL to a SDK tarball URL" >&2
            echo "(extract from Xcode on a Mac; not bundled in the osxcross asset)." >&2
            exit 1
        fi
        ARCHS=(arm64)
        SIM_ARCHS=(arm64 x86_64)
        ;;
    *)
        echo "ERROR: unsupported platform $PLAT (expect ios/macos/tvos)" >&2
        exit 1
        ;;
esac

# ---- lib 配置与源码 ----
# shellcheck disable=SC1091
source "./configs/libs/${LIB}.sh"
VERSION="$GIT_REPO_VERSION"
SRC_DIR="$ROOT_DIR/build/src/${PLAT}-cross/${REPO_DIR:-$LIB}"
if [[ ! -d "$SRC_DIR/.git" ]]; then
    mkdir -p "$(dirname "$SRC_DIR")"
    git clone --depth 1 --branch "$GIT_COMMIT" "$GIT_UPSTREAM" "$SRC_DIR" \
        || git clone "$GIT_UPSTREAM" "$SRC_DIR"
    git -C "$SRC_DIR" checkout -q "$GIT_COMMIT" || true
fi
# 应用 patches/<lib>-<version> 或 PATCH_DIR（与 mac 流程一致的目录约定）
PATCHES="${PATCH_DIR:-}"
if [[ -n "$PATCHES" && -d "$ROOT_DIR/$PATCHES" && ! -f "$SRC_DIR/.mr-patched" ]]; then
    for p in "$ROOT_DIR/$PATCHES"/*.patch; do
        [[ -e "$p" ]] && git -C "$SRC_DIR" apply "$p"
    done
    touch "$SRC_DIR/.mr-patched"
fi

# osxcross wrapper 前缀（darwin 版本随 SDK 变，动态探测）
prefix_for() { ls "$OSCROSS_HOME/bin/$1-apple-darwin"*-clang | head -1 | sed 's/-clang$//'; }

build_arch() { # $1=arch $2=sdkroot $3=deploy_flag $4=prefix_dir
    local arch="$1" sdkroot="$2" deploy="$3" prefix="$4"
    local wp; wp=$(prefix_for "$arch")
    export CC="$wp-clang" CXX="$wp-clang++" AR="$wp-ar" RANLIB="$wp-ranlib" \
           STRIP="$wp-strip" LD="$wp-ld" SDKROOT="$sdkroot"
    export CFLAGS="-isysroot $sdkroot $deploy -Os"
    export CXXFLAGS="$CFLAGS"
    export LDFLAGS="-isysroot $sdkroot $deploy"
    local build_dir="$SRC_DIR/build-cross-$PLAT-$arch"
    rm -rf "$build_dir"; mkdir -p "$build_dir"

    if [[ -f "$SRC_DIR/meson.build" ]]; then
        local cpu_family=aarch64 cpu=arm64
        [[ "$arch" == x86_64 ]] && { cpu_family=x86_64; cpu=x86_64; }
        cat > "$build_dir/cross.txt" <<EOF
[binaries]
c = '$wp-clang'
cpp = '$wp-clang++'
ar = '$wp-ar'
strip = '$wp-strip'
pkg-config = 'pkg-config'
[built-in options]
c_args = ['-isysroot', '$sdkroot', '$deploy', '-Os']
cpp_args = ['-isysroot', '$sdkroot', '$deploy', '-Os']
c_link_args = ['-isysroot', '$sdkroot', '$deploy']
cpp_link_args = ['-isysroot', '$sdkroot', '$deploy']
[host_machine]
system = 'darwin'
cpu_family = '$cpu_family'
cpu = '$cpu'
endian = 'little'
[properties]
needs_exe_wrapper = true
EOF
        meson setup "$build_dir" "$SRC_DIR" --cross-file "$build_dir/cross.txt" \
            --prefix="$prefix" --default-library=static --buildtype=release \
            ${MESON_FLAGS:-}
        ninja -C "$build_dir" -j"$(nproc)"
        ninja -C "$build_dir" install
    elif [[ -x "$SRC_DIR/configure" ]]; then
        ( cd "$build_dir" && "$SRC_DIR/configure" \
            --prefix="$prefix" --enable-static --disable-shared \
            --host="${arch}-apple-darwin" ${CONFIGURE_FLAGS:-} \
          && make -j"$(nproc)" && make install )
    elif [[ -f "$SRC_DIR/CMakeLists.txt" ]]; then
        cmake -S "$SRC_DIR" -B "$build_dir" \
            -DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_OSX_ARCHITECTURES="$arch" \
            -DCMAKE_OSX_SYSROOT="$sdkroot" \
            -DCMAKE_C_COMPILER="$wp-clang" -DCMAKE_CXX_COMPILER="$wp-clang++" \
            -DCMAKE_INSTALL_PREFIX="$prefix" -DBUILD_SHARED_LIBS=OFF \
            ${CMAKE_FLAGS:-}
        cmake --build "$build_dir" -j"$(nproc)"
        cmake --install "$build_dir"
    else
        echo "ERROR: no meson/configure/cmake build system found for $LIB" >&2
        exit 1
    fi
}

# ---- 编译各 arch 并 lipo 合 universal ----
PRODUCT="$ROOT_DIR/build/product/${PLAT}-cross"
rm -rf "$PRODUCT"; mkdir -p "$PRODUCT"

make_universal() { # $1=输出目录名 $2=sdkroot $3=deploy_flag $4..=archs
    local out_name="$1" sdkroot="$2" deploy="$3"; shift 3
    local archs=("$@")
    local first=""
    for arch in "${archs[@]}"; do
        local prefix="$PRODUCT/$out_name-$arch"
        build_arch "$arch" "$sdkroot" "$deploy" "$prefix"
        [[ -z "$first" ]] && first="$prefix"
    done
    local out="$PRODUCT/$out_name/$LIB_NAME"
    mkdir -p "$out"
    cp -R "$first/include" "$out/" 2>/dev/null || true
    mkdir -p "$out/lib"
    for lib in $LIPO_LIBS; do
        local inputs=()
        for arch in "${archs[@]}"; do inputs+=("$PRODUCT/$out_name-$arch/lib/${lib}.a"); done
        if [[ ${#inputs[@]} -eq 1 ]]; then
            cp "${inputs[0]}" "$out/lib/${lib}.a"
        else
            llvm-lipo -create "${inputs[@]}" -output "$out/lib/${lib}.a"
        fi
    done
    cp -R "$first/lib/pkgconfig" "$out/lib/" 2>/dev/null || true
    ( cd "$PRODUCT/$out_name" && zip -ryq "$DIST_DIR/${LIB}-${PLAT}-${out_name}-${VERSION}.zip" ./* )
    echo "packaged $DIST_DIR/${LIB}-${PLAT}-${out_name}-${VERSION}.zip"
}

LOG="$DIST_DIR/compile-${LIB}-${PLAT}.log"
{
    echo "linux-cross $LIB for $PLAT, SDK=$SDKROOT, archs=${ARCHS[*]}"
    git -C "$SRC_DIR" log -n 1 | cat
} > "$LOG"

make_universal universal "$SDKROOT" "$DEPLOY_FLAG" "${ARCHS[@]}" 2>&1 | tee -a "$LOG"

if [[ ${#SIM_ARCHS[@]} -gt 0 ]]; then
    SIM_SDKROOT="${SDK_DIR}/${SIM_SDK_NAME}.sdk"
    if [[ -d "$SIM_SDKROOT/usr/include" ]]; then
        make_universal universal-simulator "$SIM_SDKROOT" "$SIM_FLAG" "${SIM_ARCHS[@]}" 2>&1 | tee -a "$LOG"
    else
        echo "ERROR: $SIM_SDK_NAME SDK missing, cannot build simulator slice" >&2
        exit 1
    fi
fi

echo "done: $LIB $PLAT (linux-cross)"
ls -lh "$DIST_DIR"
