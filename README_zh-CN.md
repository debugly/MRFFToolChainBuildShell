[简体中文](README_zh-CN.md) · **English**

<div align="center">

<!-- <img src="./doc/banner.jpg" width="480" alt="MRFFToolChainBuildShell"> -->

## MRFFToolChain

![Static Badge](https://img.shields.io/badge/iOS-12.0-blue)
![Static Badge](https://img.shields.io/badge/macOS-10.14-blue)
![Static Badge](https://img.shields.io/badge/tvOS-12.0-blue)
![Static Badge](https://img.shields.io/badge/Android-5.0-blue)
![Static Badge](https://img.shields.io/badge/HarmonyOS-5.0-blue)
![GitHub License](https://img.shields.io/github/license/debugly/MRFFToolChainBuildShell)

</div>

## 为什么选择 MRFFToolChain

MRFFToolChain 是一套成熟的编译工具，编译了 4-8 代 FFmpeg 以及 ass, dav1d, x264, x265, openssl, bluray 等 5 个平台的 25 个库。已经构建好了预编译版本发布到了 Github，不要浪费时间编译了，直接去下载使用吧。

我的其他作品都使用了 MRFFToolChain，包括 [fsplayer](https://github.com/debugly/fsplayer) 、 [ijkplayer](https://github.com/debugly/ijkplayer) 、[FFmpegTutorial](https://github.com/debugly/FFmpegTutorial).

## 支持的平台


| 平台            | 架构                                        | 最低部署目标版本|
| ------------- | ----------------------------------------- | -------------- |
| iOS           | arm64、arm64\_simulator、x86\_64\_simulator | 12.0           |
| tvOS          | arm64、arm64\_simulator、x86\_64\_simulator | 12.0           |
| macOS         | arm64、x86\_64                             | 10.14          |
| Android       | arm64、armv7a、x86\_64、x86                  | 5.0 (API 21)   |
| HarmonyOS（鸿蒙） | arm64、x86\_64                             | 5.0.0 (API 12) |


## 最新动态

- FFmpeg **8.1.2** 已经准备好了
- 鸿蒙（HarmonyOS）平台已提供 libass 及其字体、文本处理依赖的预编译库
- 将所有库升级至最新版本，不少库提升了性能
- 使用 macOS 26，Xcode\_26 构建
- 安卓支持 16 KB 内存页面大小

## 下载 / 安装预编译库

直接从 GitHub 下载预编译库可以为您节省大量时间。

这些预编译库已经应用了 patches 目录下的补丁。

```bash
# 先查看帮助
./main.sh install --help
# 使用示例
./main.sh install -p macos -l ffmpeg
./main.sh install -p ios -l 'ass ffmpeg'
./main.sh install -p android -l openssl3
./main.sh install -p ohos -l "ass ffmpeg8"
```

## 自行编译

### 初始化目标库仓库

除非您修改了源代码，否则不要浪费时间编译这些库！  
脚本参数灵活，可根据需要组合使用。以下是一些常见示例：

```
# 先查看帮助
./main.sh init --help
# 为 iOS 平台准备 libass 源代码
./main.sh init -p ios -l ass
# 为 iOS 的 x86 架构准备 ffmpeg7 源代码
./main.sh init -p ios -l ffmpeg7 -a x86_64_simulator
# 为 Android 平台准备特定库的源代码
./main.sh init -p android -l "openssl ffmpeg"
# 为鸿蒙平台准备 ffmpeg8 源代码
./main.sh init -p ohos -l ffmpeg8
```

### 编译

当源代码仓库初始化完成后，就可以开始编译了。

```
# 先查看帮助
./main.sh compile --help
# 如帮助所示:
# -p 指定平台
# -c 指定操作（例如 build 用于编译，rebuild 用于重新编译）
# -l 指定要编译的库
# -a 指定 CPU 架构
```

以下代码演示如何为 iOS 平台编译 FFmpeg 7：

```
# 安装 FFmpeg7 的依赖有两种选择
# 推荐选择安装预编译方式（因为预编译的 FFmpeg7 已经包含所有依赖项）
./main.sh install -p ios -l ffmpeg7
# 另外一个选择，自己选择性地安装 FFmpeg7 的依赖库
./main.sh install -p ios -l "openssl3 opus bluray dav1d dvdnav uavs3d smb2"
# 编译 iOS 平台 arm64 架构的 FFmpeg7，并且生成 xcframework
./main.sh compile -p ios -a arm64 -l ffmpeg7 --fmwk
```

这些参数的顺序无关紧要，可以按任意顺序排列。

## 库明细

每个库的名字、版本、仓库地址，如果克隆较慢可以设置仓库镜像地址。


| 库名称        | 当前版本                           | 仓库 URL                                                                                                               | 镜像仓库 URL                                                  |
| ---------- | ------------------------------ | -------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------- |
| ffmpeg8    | 8.1.2                          | [https://github.com/FFmpeg/FFmpeg.git](https://github.com/FFmpeg/FFmpeg.git)                                         | export GIT\_FFMPEG\_UPSTREAM=git@xx:yy/FFmpeg.git         |
| ffmpeg7    | 7.1.3                          | [https://github.com/FFmpeg/FFmpeg.git](https://github.com/FFmpeg/FFmpeg.git)                                         | export GIT\_FFMPEG\_UPSTREAM=git@xx:yy/FFmpeg.git         |
| ffmpeg6    | 6.1.1                          | [https://github.com/FFmpeg/FFmpeg.git](https://github.com/FFmpeg/FFmpeg.git)                                         | export GIT\_FFMPEG\_UPSTREAM=git@xx:yy/FFmpeg.git         |
| ffmpeg5    | 5.1.6                          | [https://github.com/FFmpeg/FFmpeg.git](https://github.com/FFmpeg/FFmpeg.git)                                         | export GIT\_FFMPEG\_UPSTREAM=git@xx:yy/FFmpeg.git         |
| ffmpeg4    | 4.0.5                          | [https://github.com/FFmpeg/FFmpeg.git](https://github.com/FFmpeg/FFmpeg.git)                                         | export GIT\_FFMPEG\_UPSTREAM=git@xx:yy/FFmpeg.git         |
| ijkffmpeg  | ff4.0--ijk0.8.8--20210426--001 | [https://github.com/bilibili/FFmpeg.git](https://github.com/bilibili/FFmpeg.git)                                     | export GIT\_IJKFFMPEG\_UPSTREAM=git@xx:yy/FFmpeg.git      |
| ass        | 0.17.5                         | [https://github.com/libass/libass.git](https://github.com/libass/libass.git)                                         | export GIT\_ASS\_UPSTREAM=git@xx:yy/libass.git            |
| bluray     | 1.5.0                          | [https://code.videolan.org/videolan/libbluray.git](https://code.videolan.org/videolan/libbluray.git)                 | export GIT\_BLURAY\_UPSTREAM=git@xx:yy/libbluray.git      |
| dav1d      | 1.5.4                          | [https://code.videolan.org/videolan/dav1d.git](https://code.videolan.org/videolan/dav1d.git)                         | export GIT\_DAV1D\_UPSTREAM=git@xx:yy/dav1d.git           |
| dav2d      | 0.0.1                          | [https://code.videolan.org/videolan/dav2d](https://code.videolan.org/videolan/dav2d)                                                            | export GIT\_DAV2D\_UPSTREAM=git@xx:yy/dav2d.git           |
| dvdread    | 7.1.1                          | [https://code.videolan.org/videolan/libdvdread.git](https://code.videolan.org/videolan/libdvdread.git)               | export GIT\_DVDREAD\_UPSTREAM=git@xx:yy/libdvdread.git    |
| dvdnav     | master-9831fe01                | [https://code.videolan.org/videolan/libdvdnav.git](https://code.videolan.org/videolan/libdvdnav.git)                 | export GIT\_DVDNAV\_UPSTREAM=git@xx:yy/libdvdnav.git      |
| udfread    | 1.2.0                          | [https://code.videolan.org/videolan/libudfread.git](https://code.videolan.org/videolan/libudfread.git)               | export GIT\_UDFREAD\_UPSTREAM=git@xx:yy/libudfread.git    |
| fontconfig | 2.18.3                         | [https://gitlab.freedesktop.org/fontconfig/fontconfig.git](https://gitlab.freedesktop.org/fontconfig/fontconfig.git) | export GIT\_FONTCONFIG\_UPSTREAM=git@xx:yy/fontconfig.git |
| freetype   | 2.14.3                         | [https://gitlab.freedesktop.org/freetype/freetype.git](https://gitlab.freedesktop.org/freetype/freetype.git)         | export GIT\_FREETYPE\_UPSTREAM=git@xx:yy/freetype.git     |
| fribidi    | 1.0.16                         | [https://github.com/fribidi/fribidi.git](https://github.com/fribidi/fribidi.git)                                     | export GIT\_FRIBIDI\_UPSTREAM=git@xx:yy/fribidi.git       |
| harfbuzz   | 14.3.1                         | [https://github.com/harfbuzz/harfbuzz.git](https://github.com/harfbuzz/harfbuzz.git)                                 | export GIT\_HARFBUZZ\_UPSTREAM=git@xx:yy/harfbuzz.git     |
| openssl    | 1.1.1w                         | [https://github.com/openssl/openssl.git](https://github.com/openssl/openssl.git)                                     | export GIT\_OPENSSL\_UPSTREAM=git@xx:yy/openssl.git       |
| openssl3   | 3.5.9                          | [https://github.com/openssl/openssl.git](https://github.com/openssl/openssl.git)                                     | export GIT\_OPENSSL\_UPSTREAM=git@xx:yy/openssl.git       |
| opus       | 1.6.1                          | [https://gitlab.xiph.org/xiph/opus.git](https://gitlab.xiph.org/xiph/opus.git)                                       | export GIT\_OPUS\_UPSTREAM=git@xx:yy/opus.git             |
| smb2       | 6.2                            | [https://github.com/sahlberg/libsmb2.git](https://github.com/sahlberg/libsmb2.git)                                   | export GIT\_SMB2\_UPSTREAM=git@xx:yy/libsmb2.git          |
| soundtouch | 2.4.1                          | [https://codeberg.org/soundtouch/soundtouch.git](https://codeberg.org/soundtouch/soundtouch.git)                     | export GIT\_SOUNDTOUCH\_UPSTREAM=git@xx:yy/soundtouch.git |
| unibreak   | 7.0                            | [https://github.com/adah1972/libunibreak.git](https://github.com/adah1972/libunibreak.git)                           | export GIT\_UNIBREAK\_UPSTREAM=git@xx:yy/libunibreak.git  |
| uavs3d     | 1.2.1                          | [https://github.com/uavs3/uavs3d.git](https://github.com/uavs3/uavs3d.git)                                           | export GIT\_UAVS3D\_UPSTREAM=git@xx:yy/UAVS3D.git         |
| xml2       | 2.15.3                         | [https://github.com/GNOME/libxml2.git](https://github.com/GNOME/libxml2.git)                                         | export GIT\_FONTCONFIG\_UPSTREAM=git@xx:yy/fontconfig.git |
| yuv        | main-f94b8cf7                  | [https://github.com/debugly/libyuv.git](https://github.com/debugly/libyuv.git)                                       | export GIT\_YUV\_UPSTREAM=git@xx:yy/yuv.git               |
| webp       | v1.6.0                         | [https://github.com/debugly/libwebp.git](https://github.com/debugly/libwebp.git)                                     | export GIT\_WEBP\_UPSTREAM=git@xx:yy/webp.git             |
| placebo    | 7.360.1                        | [https://github.com/haasn/libplacebo.git](https://github.com/haasn/libplacebo.git)                                   | export GIT\_LIBPLACEBO\_UPSTREAM=git@xx:yy/libplacebo.git |
| shaderc    | 2026.3                         | [https://github.com/google/shaderc.git](https://github.com/google/shaderc.git)                                       | export GIT\_SHADERC\_UPSTREAM=git@xx:yy/shaderc.git       |
| moltenvk   | 1.4.2                          | [https://github.com/KhronosGroup/MoltenVK.git](https://github.com/KhronosGroup/MoltenVK.git)                         | export GIT\_MOLTENVK\_UPSTREAM=git@xx:yy/MoltenVK.git     |
| lcms2      | 2.19                           | [https://github.com/mm2/Little-CMS.git](https://github.com/mm2/Little-CMS.git)                                       | export GIT\_LCMS2\_UPSTREAM=git@xx:yy/Little-CMS.git      |
| dovi       | libdovi-3.4.0                  | [https://github.com/quietvoid/dovi\_tool.git](https://github.com/quietvoid/dovi_tool.git)                            | export GIT\_DOVI\_UPSTREAM=git@xx:yy/libdovi.git          |
| x264       | master                         | [https://code.videolan.org/videolan/x264.git](https://code.videolan.org/videolan/x264.git)                           | export GIT\_X264\_UPSTREAM=git@xx:yy/x264.git             |
| x265       | 4.2                            | [https://bitbucket.org/multicoreware/x265\_git.git](https://bitbucket.org/multicoreware/x265_git.git)                | export GIT\_X265\_UPSTREAM=git@xx:yy/x265.git             |


## 依赖关系

`dav2d` 可为 iOS、tvOS、macOS、Android 和鸿蒙编译独立的 AV2 解码库。
编译 FFmpeg 8 时，如果目标平台有兼容的 `dav2d`，就会自动启用 AV2 解码，可读取 IVF 格式的 AV2 视频。

编译了适用于苹果、安卓、鸿蒙三大平台的 FFmpeg4、FFmpeg5、FFmpeg6、FFmpeg7、FFmpeg8。

- fontconfig：xml2、freetype
- bluray: xml、udfread
- harfbuzz：freetype
- dvdnav：dvdread
- 适用于 ijkplayer 的 FFmpeg: openssl
- 适用于 macOS 的 placebo: shaderc,moltenvk,dovi,lcms2
- 适用于的 ass：harfbuzz、fribidi、unibreak
- 适用于安卓的 ass：harfbuzz、fribidi、unibreak、fontconfig
- 适用于鸿蒙的 ass：harfbuzz、fribidi、unibreak、fontconfig
- 适用于苹果的 FFmpeg4：openssl3、opus、bluray
- 适用于苹果的 FFmpeg5：openssl3、opus、bluray、dav1d、dvdread、uavs3d
- 适用于苹果的 FFmpeg6：openssl3、opus、bluray、dav1d、dvdread、uavs3d、smb2
- 适用于苹果的 FFmpeg7：openssl3、opus、bluray、dav1d、dvdnav、uavs3d、smb2、webp
- 适用于苹果的 FFmpeg8：openssl3、opus、bluray、dav1d、uavs3d、smb2、webp
- 适用于安卓的 FFmpeg4：openssl3、opus、bluray、soundtouch
- 适用于安卓的 FFmpeg5：openssl3、opus、bluray、dav1d、dvdread、uavs3d、soundtouch
- 适用于安卓的 FFmpeg6：openssl3、opus、bluray、dav1d、dvdread、uavs3d、smb2、soundtouch
- 适用于安卓的 FFmpeg7：openssl3、opus、bluray、dav1d、dvdnav、uavs3d、smb2、soundtouch
- 适用于安卓的 FFmpeg8：openssl3、opus、bluray、dav1d、uavs3d、smb2、soundtouch
- 适用于鸿蒙的 FFmpeg8：openssl3、opus、bluray、dav1d、uavs3d、smb2、soundtouch

## 提示

- ffmpeg 不依赖 ass 和 placebo
- fsplayer 依赖 ffmpeg 和 ass 和 placebo
- ijkplayer 依赖 ijkffmpeg
- FFmpegTutorial 依赖 fftutorial
- 安装预编译库时，会包含其所有依赖项
- 要下载预编译的 xcframework 库，使用 install 命令时添加 --fmwk 参数
- 初始化时要跳过拉取已有仓库的远程更新，使用 init 命令时添加 --skip-pull-base 参数；本地仓库不存在时仍会正常克隆。
- 目前 FFmpeg 使用 **module-full.sh** 配置，功能全但同时导致包体积略大
- 可以将所有预编译的 GitHub 库下载到自己的服务器，并在运行 install 命令前通过 MR\_DOWNLOAD\_BASEURL 指定你的服务器地址

