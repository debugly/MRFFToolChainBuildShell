#! /usr/bin/env bash

export LIB_NAME=dav2d
export LIPO_LIBS=libdav2d
export LIB_DEPENDS_BIN="meson ninja nasm"
export GIT_LOCAL_REPO=extra/dav2d
# This revision exposes the packet error API required by the FFmpeg wrapper.
export GIT_COMMIT=0.0.1
export GIT_REPO_VERSION=0.0.1
export GIT_WITH_SUBMODULE=0
export GIT_UPSTREAM=${GIT_DAV2D_UPSTREAM:-https://code.videolan.org/videolan/dav2d.git}
export REPO_DIR=dav2d
export PATCH_DIR=
export PRE_COMPILE_TAG_IOS=dav2d-0.0.1-261210105458
export PRE_COMPILE_TAG_MACOS=dav2d-0.0.1-261210105458
export PRE_COMPILE_TAG_TVOS=dav2d-0.0.1-261210105458
export PRE_COMPILE_TAG_ANDROID=dav2d-0.0.1-261210105458
export PRE_COMPILE_TAG_OHOS=dav2d-0.0.1-261210105458
