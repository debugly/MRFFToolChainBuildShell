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
# 外部依赖（opus/openssl 等）走与 mac 标准构建相同的预编译包下载流程
# （install-dependencies.sh），解压到 build/product/<plat>/universal[-simulator]/，
# ffmpeg 的 pkg-config 只看这些目录，不误用 host 库。
set -euo pipefail

# git am/apply 在无 identity 的 linux runner 上会报 Committer identity unknown
git config user.name >/dev/null 2>&1 || git config --global user.name "github-actions[bot]"
git config user.email >/dev/null 2>&1 || git config --global user.email "41898282+github-actions[bot]@users.noreply.github.com"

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
        # 优先用 setup-osxcross.sh macos 下载的专用 SDK（Xcode 16.2 / 15.2），
        # 没有时回退到工具链包内含的社区 MacOSX SDK。
        if [[ -d "$SDK_DIR/MacOSX.sdk/usr/include" ]]; then
            SDKROOT="$SDK_DIR/MacOSX.sdk"
        else
            SDKROOT=$(ls -d "$OSCROSS_HOME"/SDK/MacOSX*.sdk 2>/dev/null | head -1)
        fi
        [[ -n "${SDKROOT:-}" ]] || { echo "ERROR: MacOSX SDK not found (run setup-osxcross.sh macos)" >&2; exit 1; }
        TARGET_OS="macosx10.14"
        ARCHS=(arm64 x86_64)
        SIM_ARCHS=()
        ;;
    ios|tvos)
        if [[ "$PLAT" == ios ]]; then
            SDK_NAME=iPhoneOS; SIM_SDK_NAME=iPhoneSimulator; TARGET_OS="ios12.0"; SIM_TARGET_OS="ios12.0-simulator"
        else
            SDK_NAME=AppleTVOS; SIM_SDK_NAME=AppleTVSimulator; TARGET_OS="tvos12.0"; SIM_TARGET_OS="tvos12.0-simulator"
        fi
        SDKROOT="${SDK_DIR}/${SDK_NAME}.sdk"
        if [[ ! -d "$SDKROOT/usr/include" ]]; then
            echo "ERROR: $SDK_NAME SDK missing for linux-cross $PLAT build." >&2
            echo "Run setup-osxcross.sh $PLAT first (downloads the $PLAT SDK" >&2
            echo "release asset), or place ${SDK_NAME}.sdk under $SDK_DIR." >&2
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

# deployment target 按 lib 覆盖（照官方 shaderc/placebo 脚本）
case "$LIB:$PLAT" in
    shaderc:macos|placebo:macos) TARGET_OS="macosx11.0" ;;
    shaderc:ios)  TARGET_OS="ios13.0";  SIM_TARGET_OS="ios13.0-simulator" ;;
    shaderc:tvos) TARGET_OS="tvos13.0"; SIM_TARGET_OS="tvos13.0-simulator" ;;
esac

# ---- lib 配置与源码 ----
# shellcheck disable=SC1091
source "./configs/libs/${LIB}.sh"
VERSION="$GIT_REPO_VERSION"
SRC_DIR="$ROOT_DIR/build/src/${PLAT}-cross/${REPO_DIR:-$LIB}"
if [[ ! -d "$SRC_DIR/.git" ]]; then
    mkdir -p "$(dirname "$SRC_DIR")"
    # 上游偶发 504（如 codeberg 并行 clone soundtouch 时），重试并清掉
    # 失败留下的残目录，否则第二次 clone 会因目录非空直接失败。
    clone_ok=0
    for attempt in 1 2 3; do
        rm -rf "$SRC_DIR"
        if git clone --depth 1 --branch "$GIT_COMMIT" "$GIT_UPSTREAM" "$SRC_DIR" \
            || { rm -rf "$SRC_DIR"; git clone "$GIT_UPSTREAM" "$SRC_DIR"; }; then
            clone_ok=1; break
        fi
        echo "clone $GIT_UPSTREAM failed (attempt $attempt/3), retrying..." >&2
        sleep $((attempt * 5))
    done
    if [[ "$clone_ok" != 1 ]]; then
        # git 服务持续 504 时（如 codeberg 对 soundtouch），archive
        # tarball 往往还能下：github/codeberg 都支持 /archive/<ref>.tar.gz。
        case "$GIT_UPSTREAM:$GIT_COMMIT" in
            https://github.com/*:*|https://codeberg.org/*:*)
                if [[ "$GIT_COMMIT" != */* && "$GIT_COMMIT" != local ]]; then
                    archive_url="${GIT_UPSTREAM%.git}/archive/${GIT_COMMIT}.tar.gz"
                    echo "falling back to archive tarball: $archive_url" >&2
                    rm -rf "$SRC_DIR"; mkdir -p "$SRC_DIR"
                    if curl -fL --retry 3 "$archive_url" \
                        | tar -xz -C "$SRC_DIR" --strip-components=1; then
                        git -C "$SRC_DIR" init -q
                        git -C "$SRC_DIR" add -Af  # -f: tarball 里被 .gitignore 的已跟踪文件（如 soundtouch_config.h）也要入库
                        git -C "$SRC_DIR" commit -qm "archive $GIT_COMMIT from $GIT_UPSTREAM"
                        clone_ok=1
                    fi
                fi
                ;;
        esac
    fi
    [[ "$clone_ok" == 1 ]] || { echo "ERROR: clone $GIT_UPSTREAM failed after 3 attempts" >&2; exit 1; }
    git -C "$SRC_DIR" checkout -q "$GIT_COMMIT" || true
fi
# freetype/placebo 等需要子模块（官方 GIT_WITH_SUBMODULE=1）
if [[ "${GIT_WITH_SUBMODULE:-0}" == 1 && -f "$SRC_DIR/.gitmodules" ]]; then
    git -C "$SRC_DIR" submodule update --init --recursive --depth 1 \
        || git -C "$SRC_DIR" submodule update --init --recursive
fi

# ---- 逐 lib 专用 flags（照官方 do-compile/apple/<lib>.sh）----
# 通用自动探测丢了这些参数是 ass/bluray/webp 等失败的主因。
BUILD_SYSTEM=""
case "$LIB" in
    webp)       CMAKE_FLAGS="-DWEBP_LINK_STATIC=ON -DCMAKE_MACOSX_BUNDLE=NO -DWEBP_ENABLE_SIMD=ON -DWEBP_BUILD_ANIM_UTILS=OFF -DWEBP_BUILD_CWEBP=OFF -DWEBP_BUILD_DWEBP=OFF -DWEBP_BUILD_GIF2WEBP=OFF -DWEBP_BUILD_IMG2WEBP=OFF -DWEBP_BUILD_VWEBP=OFF -DWEBP_BUILD_WEBPINFO=OFF -DWEBP_BUILD_LIBWEBPMUX=OFF -DWEBP_BUILD_WEBPMUX=OFF -DWEBP_BUILD_EXTRAS=OFF -DWEBP_NEAR_LOSSLESS=OFF" ;;
    soundtouch) CMAKE_FLAGS="-DSOUNDSTRETCH=0" ;;
    uavs3d)     CMAKE_SRC="$SRC_DIR/source"; CMAKE_FLAGS="-DCOMPILE_10BIT=1" ;;
    opus)       BUILD_SYSTEM=cmake ;;  # 官方走 cmake，meson 默认选项会编 docs/tests
    ass)        MESON_FLAGS="-Dtest=disabled -Dprofile=disabled -Dfontconfig=disabled -Dcoretext=enabled -Dasm=disabled -Dlibunibreak=enabled" ;;
    bluray)     MESON_FLAGS="-Denable_docs=false -Denable_tools=false -Denable_devtools=false -Denable_examples=false -Dbdj_jar=disabled -Dfontconfig=disabled -Dfreetype=disabled -Dlibxml2=enabled --wrap-mode=nofallback" ;;
    harfbuzz)   MESON_FLAGS="-Ddocs=disabled -Dcairo=disabled -Dchafa=disabled -Dtests=disabled -Dfreetype=enabled -Dgpu=disabled" ;;
    freetype)   MESON_FLAGS="-Dpng=disabled -Dharfbuzz=disabled" ;;
    fribidi)    MESON_FLAGS="-Ddocs=false -Dbin=false -Dtests=false" ;;
    openssl|openssl3) BUILD_SYSTEM=openssl ;;
    x264)       CONFIGURE_FLAGS="--enable-pic --disable-cli" ;;
    x265)       CMAKE_SRC="$SRC_DIR/source"
                CMAKE_FLAGS="-DENABLE_SHARED=OFF -DENABLE_CLI=OFF -DENABLE_LIBNUMA=OFF" ;;
    shaderc)    CMAKE_FLAGS="-DSHADERC_SKIP_TESTS=ON -DCMAKE_MACOSX_BUNDLE=OFF" ;;
    placebo)    MESON_FLAGS="-Dvulkan=enabled -Dshaderc=enabled -Dglslang=disabled -Dopengl=disabled -Dd3d11=disabled -Dlcms=enabled -Dtests=false -Dbench=false -Ddemos=false -Dxxhash=disabled" ;;
    fontconfig) MESON_FLAGS="-Ddoc=disabled -Dtests=disabled -Dtools=disabled -Dcache-build=disabled -Dnls=disabled -Dxml-backend=libxml2 -Dfontations=disabled --wrap-mode=nofallback" ;;
    dvdread)    MESON_FLAGS="-Dlibdvdcss=disabled -Denable_docs=false" ;;
    dvdnav)     CONFIGURE_FLAGS="--disable-dependency-tracking --disable-silent-rules --disable-apidoc" ;;
    lcms2)      MESON_FLAGS="-Dtests=disabled -Djpeg=disabled -Dtiff=disabled -Dutils=false -Dversionedlibs=false" ;;
esac
# 应用 patches/<lib>-<version> 或 PATCH_DIR（与 mac 流程一致的目录约定）
PATCHES="${PATCH_DIR:-}"
if [[ -n "$PATCHES" && ! -d "$ROOT_DIR/$PATCHES" && -d "$ROOT_DIR/configs/libs/$PATCHES" ]]; then
    PATCHES="configs/libs/$PATCHES"
fi
if [[ -n "$PATCHES" && -d "$ROOT_DIR/$PATCHES" && ! -f "$SRC_DIR/.mr-patched" ]]; then
    for p in "$ROOT_DIR/$PATCHES"/*.patch; do
        [[ -e "$p" ]] && git -C "$SRC_DIR" apply "$p"
    done
    touch "$SRC_DIR/.mr-patched"
fi

# 源码预处理（只跑一次）：shaderc 拉 third_party，placebo 拉子模块+修 utils_gen
if [[ "$LIB" == shaderc && ! -d "$SRC_DIR/third_party/glslang" ]]; then
    ( cd "$SRC_DIR" && chmod +x ./utils/git-sync-deps && ./utils/git-sync-deps )
fi
if [[ "$LIB" == placebo ]]; then
    git -C "$SRC_DIR" submodule update --init --recursive --depth 1 \
        || git -C "$SRC_DIR" submodule update --init --recursive
    sed -i 's/registry = VkXML(ET.parse(xmlfile))/registry = VkXML(ET.parse(xmlfile).getroot())/g' \
        "$SRC_DIR/src/vulkan/utils_gen.py" 2>/dev/null || true
fi

# 编译器：直接用 clang + -target（osxcross wrapper 只认 macOS target，
# iOS/tvOS 无法通过 wrapper；纯 clang + -isysroot 三平台通用，
# framework/系统库链接走 SDK 内 .tbd 存根 + ld64.lld）。
CLANG="$(command -v clang)" CXX_BIN="$(command -v clang++)"
[[ -n "$CLANG" ]] || { echo "ERROR: clang not found (apt install clang llvm)" >&2; exit 1; }

# ---- 外部依赖预编译包（与 mac 标准构建同一流程）----
# install-dependencies.sh 按 lib/平台映射下载依赖 zip 并修正 .pc 路径，
# 无依赖映射的 lib 自动空转。独立子进程跑，避免其变量污染本脚本；
# 下载失败直接退出，不产出缺依赖的残缺包。
# 该脚本是 zsh 脚本，linux-cross job 的 apt 清单里没有 zsh，缺失时补装。
if ! command -v zsh >/dev/null 2>&1; then
    sudo apt-get update -qq && sudo apt-get install -y -qq zsh \
        || { echo "ERROR: zsh not found and apt install failed" >&2; exit 1; }
fi
( cd "$ROOT_DIR" && zsh .github/workflows/install-dependencies.sh "$LIB" "$PLAT" ) \
    || { echo "ERROR: install-dependencies failed for $LIB $PLAT" >&2; exit 1; }

# ffmpeg Apple 标准依赖含 webp（install-dependencies 里单独第二次调用安装）。
# CI 曾出现 webp 未进 auto-detect 的情况：显式校验其 .pc 已落地，缺失则
# 直接补装一次，仍缺失就报错退出，不再静默产出无 webp 的包。
if [[ "$LIB" == ffmpeg* || "$LIB" == ijkffmpeg ]]; then
    webp_pc="$ROOT_DIR/build/product/$PLAT/universal/webp/lib/pkgconfig/libwebp.pc"
    if [[ ! -f "$webp_pc" ]]; then
        echo "webp pc missing after install-dependencies, installing webp directly"
        ( cd "$ROOT_DIR" && bash ./main.sh install -l webp -p "$PLAT" ) \
            || { echo "ERROR: direct webp install failed for $PLAT" >&2; exit 1; }
    fi
    [[ -f "$webp_pc" ]] \
        || { echo "ERROR: libwebp.pc still missing: $webp_pc" >&2; exit 1; }
    echo "libwebp pc present: $webp_pc"
fi

build_arch() { # $1=arch $2=sdkroot $3=target_os $4=prefix_dir
    local arch="$1" sdkroot="$2" target_os="$3" prefix="$4"
    local triple="${arch}-apple-${target_os}"
    export CC="$CLANG -target $triple" CXX="$CXX_BIN -target $triple" \
           AR="llvm-ar" RANLIB="llvm-ranlib" STRIP="llvm-strip" LD="ld64.lld" NM="llvm-nm" OBJDUMP="llvm-objdump" SDKROOT="$sdkroot"
    export CFLAGS="-target $triple -isysroot $sdkroot -Os"
    export CXXFLAGS="$CFLAGS"
    export LDFLAGS="-target $triple -isysroot $sdkroot -fuse-ld=lld"
    local build_dir="$SRC_DIR/build-cross-$PLAT-$arch"
    rm -rf "$build_dir"; mkdir -p "$build_dir"
    local is_sim=0; [[ "$target_os" == *simulator* ]] && is_sim=1
    # per-arch flags（simulator 关 asm，照官方 x264/x265 脚本）
    [[ "$LIB" == x264 && $is_sim == 1 ]] && CONFIGURE_FLAGS="${CONFIGURE_FLAGS:-} --disable-asm"
    [[ "$LIB" == x265 && $is_sim == 1 ]] && CMAKE_FLAGS="${CMAKE_FLAGS:-} -DENABLE_ASSEMBLY=OFF"
    # x264/x265 x86_64 nasm 对象注入 LC_BUILD_VERSION（复用官方 wrapper）
    if [[ "$LIB" == x264 || "$LIB" == x265 ]] && command -v nasm >/dev/null; then
        export MR_REAL_NASM="$(command -v nasm)" MR_PLAT="$PLAT" MR_IS_SIMULATOR="$is_sim"
        MR_DEPLOYMENT_TARGET_VER=$(echo "$target_os" | sed -E 's/^[a-z]+//; s/-simulator$//')
        export MR_DEPLOYMENT_TARGET_VER
        mkdir -p "$build_dir/nasm-shim"
        ln -sfn "$ROOT_DIR/tools/nasm-macho-wrapper.sh" "$build_dir/nasm-shim/nasm"
        export PATH="$build_dir/nasm-shim:$PATH"
    fi

    # 依赖 pkg-config 注入（所有构建系统）：只看预编译依赖目录，
    # simulator 用 universal-simulator，device/macos 用 universal。
    local uni_dir=universal
    [[ "$target_os" == *simulator* ]] && uni_dir=universal-simulator
    local pc_dirs=() dep_prefixes=()
    for d in "$ROOT_DIR/build/product/$PLAT/$uni_dir"/*/lib/pkgconfig; do
        [[ -d "$d" ]] && pc_dirs+=("$d")
    done
    for d in "$ROOT_DIR/build/product/$PLAT/$uni_dir"/*/; do
        [[ -d "$d" ]] && dep_prefixes+=("${d%/}")
    done
    if [[ ${#pc_dirs[@]} -eq 0 ]]; then mkdir -p "$build_dir/empty-pc"; pc_dirs=("$build_dir/empty-pc"); fi
    if [[ ${#pc_dirs[@]} -gt 0 ]]; then
        export PKG_CONFIG_LIBDIR=$(IFS=:; echo "${pc_dirs[*]}")
        export PKG_CONFIG_PATH="$PKG_CONFIG_LIBDIR"
        export CMAKE_PREFIX_PATH=$(IFS=:; echo "${dep_prefixes[*]}")
        echo "pkg-config libdir: $PKG_CONFIG_LIBDIR"
    fi

    # autotools 源码无 configure 时生成（dvdread/dvdnav/unibreak/lcms2）
    if [[ ! -x "$SRC_DIR/configure" && ! -f "$SRC_DIR/meson.build" && ! -f "$SRC_DIR/CMakeLists.txt" ]]; then
        if [[ -x "$SRC_DIR/autogen.sh" ]]; then
            ( cd "$SRC_DIR" && ./autogen.sh ) || ( cd "$SRC_DIR" && autoreconf -if )
        elif [[ -f "$SRC_DIR/configure.ac" || -f "$SRC_DIR/configure.in" ]]; then
            ( cd "$SRC_DIR" && autoreconf -if )
        fi
    fi

    if [[ "$BUILD_SYSTEM" == openssl ]]; then
        local ossl_target
        case "$PLAT:$arch" in
            macos:x86_64) ossl_target=darwin64-x86_64-cc ;;
            macos:arm64)  ossl_target=darwin64-arm64-cc ;;
            *)            ossl_target=iphoneos-cross ;;
        esac
        local ossl_extra=""; [[ $is_sim == 1 && $arch == x86_64 ]] && ossl_extra="no-asm"
        # no-apps 是 OpenSSL 3.x 选项，1.1.1 Configure 会直接报错；
        # build_libs + install_dev 本就不编/不装 apps。
        # darwin-common 用 $(CROSS_TOP)/SDKs/$(CROSS_SDK) 拼 isysroot，造 symlink 布局
        local cross_top="$build_dir/cross-top"
        mkdir -p "$cross_top/SDKs"
        ln -sfn "$sdkroot" "$cross_top/SDKs/$(basename "$sdkroot")"
        ( cd "$SRC_DIR"
          [[ -f Makefile ]] && make distclean >/dev/null 2>&1 || true
          CROSS_TOP="$cross_top" CROSS_SDK="$(basename "$sdkroot")" \
          ./Configure no-shared no-engine no-dynamic-engine \
              no-static-engine no-dso no-ui-console no-tests \
              --prefix="$prefix" --openssldir="$prefix" \
              enable-ec_nistp_64_gcc_128 --release $ossl_extra "$ossl_target" \
            && make build_libs -j"$(nproc)" && make install_dev )
    elif [[ "$BUILD_SYSTEM" != cmake && -f "$SRC_DIR/meson.build" ]]; then
        if [[ "$LIB" == placebo ]]; then
            # 官方 shaderc 产物无 shaderc.pc，合成一份供 libplacebo 查找
            if ! pkg-config --exists shaderc 2>/dev/null; then
                local shaderc_prefix
                shaderc_prefix=$(echo "$ROOT_DIR/build/product/$PLAT/$uni_dir"/[Ss]haderc)
                if [[ -d "$shaderc_prefix" ]]; then
                    mkdir -p "$build_dir/pc"
                    cat > "$build_dir/pc/shaderc.pc" <<PCEOF
prefix=$shaderc_prefix
libdir=\${prefix}/lib
includedir=\${prefix}/include
Name: shaderc
Description: shaderc_combined (synthesized for linux-cross placebo)
Version: 2026.3
Libs: -L\${libdir} -lshaderc_combined
Libs.private: -lc++
Cflags: -I\${includedir}
PCEOF
                    export PKG_CONFIG_LIBDIR="$build_dir/pc:${PKG_CONFIG_LIBDIR:-}"
                    export PKG_CONFIG_PATH="$PKG_CONFIG_LIBDIR"
                fi
            fi
            for pc in lcms2 vulkan shaderc; do
                pkg-config --exists "$pc" || { echo "ERROR: placebo dep pc missing: $pc" >&2; exit 1; }
            done
        fi
        local cpu_family=aarch64 cpu=arm64
        [[ "$arch" == x86_64 ]] && { cpu_family=x86_64; cpu=x86_64; }
        local EXTRA_C_ARGS=""
        [[ "$LIB" == placebo ]] && EXTRA_C_ARGS=", '-U_LIBCPP_ENABLE_ASSERTIONS'"
        cat > "$build_dir/cross.txt" <<EOF
[binaries]
c = '$CLANG'
cpp = '$CXX_BIN'
objc = '$CLANG'
objcpp = '$CXX_BIN'
ar = 'llvm-ar'
strip = 'llvm-strip'
pkg-config = 'pkg-config'
[built-in options]
c_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-Os'${EXTRA_C_ARGS:-}]
cpp_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-Os'${EXTRA_C_ARGS:-}]
objc_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-Os']
objcpp_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-Os']
c_link_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-fuse-ld=lld']
cpp_link_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-fuse-ld=lld']
objc_link_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-fuse-ld=lld']
objcpp_link_args = ['-target', '$triple', '-isysroot', '$sdkroot', '-fuse-ld=lld']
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
        if [[ "$LIB" == ffmpeg* || "$LIB" == ijkffmpeg ]]; then
            # ffmpeg configure 不认 autotools 的 --host；复用 mac 标准构建的
            # ffconfig（module-full + auto-detect-third-libs）拼参数。
            # pkg-config 只看预编译依赖的 .pc 目录（simulator 用
            # universal-simulator，device/macos 用 universal），
            # PKG_CONFIG_PATH/LIBDIR 都只指向预编译依赖目录（LIBDIR 替换
            # 默认搜索路径隔离 host 库），auto-detect 据此启用第三方库。
            local uni_dir=universal
            [[ "$target_os" == *simulator* ]] && uni_dir=universal-simulator
            local pc_dirs=()
            for d in "$ROOT_DIR/build/product/$PLAT/$uni_dir"/*/lib/pkgconfig; do
                [[ -d "$d" ]] && pc_dirs+=("$d")
            done
            local pc_libdir="$prefix/lib/pkgconfig"
            if [[ ${#pc_dirs[@]} -gt 0 ]]; then
                pc_libdir=$(IFS=:; echo "${pc_dirs[*]}")
            fi
            # 依赖 include/lib 直给：ffmpeg<=7 的 configure 只在
            # libwebp_encoder 启用时才 require_pkg_config libwebp，
            # module-full 禁用 encoder 后 decoder 编译找不到 webp/decode.h
            # （mac 上靠 brew 头文件掩盖）。其余依赖同理兜底。
            local dep_cflags="" dep_ldflags=""
            for d in "$ROOT_DIR/build/product/$PLAT/$uni_dir"/*/; do
                [[ -d "${d}include" ]] && dep_cflags="$dep_cflags -I${d}include"
                [[ -d "${d}lib" ]] && dep_ldflags="$dep_ldflags -L${d}lib"
            done
            (
                export MR_PLAT="$PLAT" MR_ARCH="$arch" MR_FF_ARCH="$arch" \
                       MR_TAGET_OS=darwin MR_SYS_ROOT="$sdkroot" MR_FORCE_CROSS=1 \
                       MR_BUILD_PREFIX="$prefix" MR_BUILD_SOURCE="$SRC_DIR" \
                       MR_CC="$CLANG -target $triple" \
                       MR_DEFAULT_CFLAGS="-isysroot $sdkroot -Os" \
                       PKG_CONFIG_PATH="$pc_libdir" PKG_CONFIG_LIBDIR="$pc_libdir"
                # 探针：auto-detect 前先确认关键依赖可被 pkg-config 找到，
                # 找不到时打印错误详情，便于定位（不中断，auto-detect 仍会跑）。
                echo "pkg-config probe (libwebp): $(pkg-config --modversion libwebp 2>&1 || pkg-config --print-errors --libs libwebp 2>&1)"
                # ffconfig 脚本按无 set -u 编写（直接引用未定义变量）
                set +u
                # shellcheck disable=SC1091
                source "$ROOT_DIR/configs/ffconfig/module-full.sh"
                # shellcheck disable=SC1091
                source "$ROOT_DIR/configs/ffconfig/auto-detect-third-libs.sh"
                set -u
                cd "$build_dir" && "$SRC_DIR/configure" \
                    $COMMON_FF_CFG_FLAGS $THIRD_CFG_FLAGS \
                    --cc="$CLANG -target $triple" \
                    --as="perl $ROOT_DIR/tools/gas-preprocessor.pl -arch $arch -- $CLANG -target $triple" \
                    --ar=llvm-ar --ranlib=llvm-ranlib --strip=llvm-strip --nm=llvm-nm \
                    --extra-cflags="-isysroot $sdkroot -Os$dep_cflags -Wno-error=int-conversion -Wno-error=incompatible-pointer-types" \
                    --extra-cxxflags="-isysroot $sdkroot -Os$dep_cflags -Wno-error=int-conversion -Wno-error=incompatible-pointer-types" \
                    --extra-ldflags="-isysroot $sdkroot -fuse-ld=lld$dep_ldflags" \
                    ${CONFIGURE_FLAGS:-} \
                  && make -j"$(nproc)" && make install
            )
        else
            local host_triple="${arch}-apple-darwin"
            [[ "$LIB" == x264 && "$arch" == arm64 ]] && host_triple="aarch64-apple-darwin"
            ( cd "$build_dir" && "$SRC_DIR/configure" \
                --prefix="$prefix" --enable-static --disable-shared \
                --host="$host_triple" ${CONFIGURE_FLAGS:-} \
              && make -j"$(nproc)" && make install )
        fi
    elif [[ -f "$SRC_DIR/CMakeLists.txt" ]]; then
        cmake -S "${CMAKE_SRC:-$SRC_DIR}" -B "$build_dir" \
            -DCMAKE_SYSTEM_NAME=Darwin -DCMAKE_SYSTEM_PROCESSOR="$arch" -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES="$arch" \
            -DCMAKE_OSX_SYSROOT="$sdkroot" \
            -DCMAKE_C_COMPILER="$CLANG" -DCMAKE_CXX_COMPILER="$CXX_BIN" -DCMAKE_ASM_COMPILER="$CLANG" -DCMAKE_AR="$(command -v llvm-ar)" -DCMAKE_RANLIB="$(command -v llvm-ranlib)" -DCMAKE_INSTALL_NAME_TOOL="$(command -v llvm-install-name-tool)" -DCMAKE_ASM_COMPILER_TARGET="$triple" \
            -DCMAKE_C_COMPILER_TARGET="$triple" -DCMAKE_CXX_COMPILER_TARGET="$triple" \
            -DCMAKE_INSTALL_PREFIX="$prefix" -DBUILD_SHARED_LIBS=OFF \
            ${CMAKE_FLAGS:-}
        if [[ "$LIB" == uavs3d ]]; then cmake --build "$build_dir" -j"$(nproc)" --target uavs3d; else cmake --build "$build_dir" -j"$(nproc)"; fi
        cmake --install "$build_dir"
        # 官方 post-install：x265 pc 追加 -lc++，shaderc 删 pc
        if [[ "$LIB" == x265 && -f "$prefix/lib/pkgconfig/x265.pc" ]]; then
            sed -i 's/Libs.private: \(.*\)/Libs.private: \1 -lc++/' "$prefix/lib/pkgconfig/x265.pc"
        fi
        if [[ "$LIB" == shaderc ]]; then rm -f "$prefix"/lib/pkgconfig/{SPIRV-Tools-shared,SPIRV-Tools,shaderc,shaderc_static}.pc; fi
    else
        echo "ERROR: no meson/configure/cmake build system found for $LIB" >&2
        exit 1
    fi
}

# ---- 编译各 arch 并 lipo 合 universal ----
PRODUCT="$ROOT_DIR/build/product/${PLAT}-cross"
rm -rf "$PRODUCT"; mkdir -p "$PRODUCT"

make_universal() { # $1=输出目录名 $2=sdkroot $3=target_os $4..=archs
    local out_name="$1" sdkroot="$2" target_os="$3"; shift 3
    local archs=("$@")
    local first=""
    for arch in "${archs[@]}"; do
        local prefix="$PRODUCT/$out_name-$arch"
        build_arch "$arch" "$sdkroot" "$target_os" "$prefix"
        [[ -z "$first" ]] && first="$prefix"
    done
    local out="$PRODUCT/$out_name/$LIB_NAME"
    mkdir -p "$out"
    cp -R "$first/include" "$out/" 2>/dev/null || true
    mkdir -p "$out/lib"
    for lib in $LIPO_LIBS; do
        local inputs=()
        for arch in "${archs[@]}"; do
            local in="$PRODUCT/$out_name-$arch/lib/${lib}.a"
            # soundtouch 产物是 libSoundTouch.a（大小写不同）
            [[ -f "$in" ]] || in=$(ls "$PRODUCT/$out_name-$arch/lib/"*.a 2>/dev/null | grep -i "/${lib}.a$" | head -1)
            inputs+=("$in")
        done
        if [[ ${#inputs[@]} -eq 1 ]]; then
            cp "${inputs[0]}" "$out/lib/${lib}.a"
        else
            llvm-lipo -create "${inputs[@]}" -output "$out/lib/${lib}.a"
        fi
    done
    cp -R "$first/lib/pkgconfig" "$out/lib/" 2>/dev/null || true
    # ffmpeg 私有头文件（照官方 do-compile/apple/ffmpeg.sh 清单）：
    # make install 只装公开头，ffmpeg-kit/hls.c 还需要这些私有头。
    # config.h/config_components.h 在 out-of-tree build 目录（取首 arch，
    # 与 include 取首 arch 一致），其余在源码目录。
    if [[ "$LIB" == ffmpeg* ]]; then
        local ff_build="$SRC_DIR/build-cross-$PLAT-${archs[0]}"
        mkdir -p "$out/include/libffmpeg" "$out/include/libavformat" \
                 "$out/include/libavcodec/x86" "$out/include/libavutil/x86"
        cp -f "$ff_build/config.h" "$out/include/libffmpeg/"
        cp -f "$ff_build/config_components.h" "$out/include/libffmpeg/" 2>/dev/null || true
        cp -f "$SRC_DIR/libavutil/getenv_utf8.h" "$out/include/libavutil/" 2>/dev/null || true
        cp -f "$SRC_DIR/libavutil/internal.h" "$out/include/libavutil/"
        cp -f "$SRC_DIR/libavutil/libm.h" "$out/include/libavutil/"
        cp -f "$SRC_DIR/libavutil/attributes_internal.h" "$out/include/libavutil/" 2>/dev/null || true
        cp -f "$SRC_DIR/libavcodec/mathops.h" "$out/include/libavcodec/"
        cp -f "$SRC_DIR/libavcodec/x86/mathops.h" "$out/include/libavcodec/x86/"
        cp -f "$SRC_DIR/libavutil/x86/asm.h" "$out/include/libavutil/x86/"
        cp -f "$SRC_DIR/libavformat/demux.h" "$out/include/libavformat/" 2>/dev/null || true
        cp -f "$SRC_DIR/libavformat/http.h" "$out/include/libavformat/" 2>/dev/null || true
        cp -f "$SRC_DIR/libavformat/hls_sample_encryption.h" "$out/include/libavformat/" 2>/dev/null || true
        echo "packaged ffmpeg private headers"
    elif [[ "$LIB" == ijkffmpeg ]]; then
        # 照官方 do-compile/apple/ijkffmpeg.sh：只拷 config.h
        mkdir -p "$out/include/libffmpeg"
        cp -f "$SRC_DIR/build-cross-$PLAT-${archs[0]}/config.h" \
              "$out/include/libffmpeg/config.h"
    fi
    # .pc 修正（照官方 do-compile/apple/any.sh）：prefix/libdir/includedir
    # 指向官方布局 build/product/<plat>/universal[-simulator]/<lib>，
    # 而非本机 per-arch prefix；.tbd 路径换 -lNAME，删 SDK include 路径。
    if ls "$out/lib/pkgconfig"/*.pc >/dev/null 2>&1; then
        local pc_prefix="$ROOT_DIR/build/product/$PLAT/$out_name/$LIB_NAME"
        local pc
        for pc in "$out/lib/pkgconfig"/*.pc; do
            sed -i.bak \
                -e "s|^prefix=.*|prefix=$pc_prefix|" \
                -e "s|^libdir=.*|libdir=$pc_prefix/lib|" \
                -e "s|^includedir=.*|includedir=$pc_prefix/include|" \
                -e 's|[^ ]*lib\([^ /]*\)\.tbd|-l\1|g' \
                -e 's|-I/Applications/Xcode[^ ]*usr/include||g' \
                -e 's|-I/[^ ]*/SDKs/[^ ]*/usr/include||g' \
                -e 's|-I/[^ ]*\.sdk/usr/include||g' \
                "$pc" && rm -f "$pc.bak"
        done
        echo "fixed pkgconfig prefix: $pc_prefix"
    fi
    # 官方发布 zip 包含 ffmpeg + 全部外部依赖目录。依赖预编译包由
    # install-dependencies 解压在 build/product/<plat>/universal[-simulator]/<dep>/，
    # 打包前拷进产物目录（simulator 对应 universal-simulator）再 zip；
    # 无依赖的 lib 该目录不存在/为空，自动跳过，不受影响。
    local deps_dir="$ROOT_DIR/build/product/$PLAT/$out_name"
    if [[ -d "$deps_dir" ]]; then
        for dep in "$deps_dir"/*/; do
            [[ -d "$dep" ]] || continue
            local dep_name
            dep_name=$(basename "$dep")
            [[ "$dep_name" == "$LIB_NAME" ]] && continue
            rm -rf "$PRODUCT/$out_name/$dep_name"
            cp -R "$dep" "$PRODUCT/$out_name/$dep_name"
            echo "packaging dependency: $dep_name"
        done
    fi
    rm -f "$DIST_DIR/${LIB}-${PLAT}-${out_name}-${VERSION}.zip"
    ( cd "$PRODUCT/$out_name" && zip -ryq "$DIST_DIR/${LIB}-${PLAT}-${out_name}-${VERSION}.zip" ./* )
    echo "packaged $DIST_DIR/${LIB}-${PLAT}-${out_name}-${VERSION}.zip"
}

LOG="$DIST_DIR/compile-${LIB}-${PLAT}.log"
{
    echo "linux-cross $LIB for $PLAT, SDK=$SDKROOT, archs=${ARCHS[*]}"
    git -C "$SRC_DIR" log -n 1 | cat
} > "$LOG"

make_universal universal "$SDKROOT" "$TARGET_OS" "${ARCHS[@]}" 2>&1 | tee -a "$LOG"

if [[ ${#SIM_ARCHS[@]} -gt 0 ]]; then
    SIM_SDKROOT="${SDK_DIR}/${SIM_SDK_NAME}.sdk"
    if [[ -d "$SIM_SDKROOT/usr/include" ]]; then
        make_universal universal-simulator "$SIM_SDKROOT" "$SIM_TARGET_OS" "${SIM_ARCHS[@]}" 2>&1 | tee -a "$LOG"
    else
        echo "ERROR: $SIM_SDK_NAME SDK missing, cannot build simulator slice" >&2
        exit 1
    fi
fi

echo "done: $LIB $PLAT (linux-cross)"
ls -lh "$DIST_DIR"
