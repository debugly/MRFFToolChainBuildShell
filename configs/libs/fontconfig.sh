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
# 
# 

export LIB_NAME='fontconfig'
export LIPO_LIBS="libfontconfig"
# fontconfig 2.18.3 needs meson>=1.11 (pip, see install_depends) and gperf
export LIB_DEPENDS_BIN="meson ninja pkg-config gperf"
export GIT_LOCAL_REPO=extra/fontconfig
export GIT_COMMIT=2.18.3
export REPO_DIR=fontconfig
export GIT_REPO_VERSION=2.18.3

# you can export GIT_FONTCONFIG_UPSTREAM=git@xx:yy/fontconfig.git use your mirror
export GIT_UPSTREAM="${GIT_FONTCONFIG_UPSTREAM:-https://gitlab.freedesktop.org/fontconfig/fontconfig.git}"

# pre compiled
export PRE_COMPILE_TAG_IOS=fontconfig-2.16.0-250226074147
export PRE_COMPILE_TAG_TVOS=fontconfig-2.16.0-250226074147
export PRE_COMPILE_TAG_MACOS=fontconfig-2.16.0-250226074147
export PRE_COMPILE_TAG_ANDROID=fontconfig-2.18.3-260827104627
export PRE_COMPILE_TAG_OHOS=fontconfig-2.18.3-261031222341
