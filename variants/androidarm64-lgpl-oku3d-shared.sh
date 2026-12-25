#!/bin/bash
source "$(dirname "$BASH_SOURCE")"/android-install-shared.sh
source "$(dirname "$BASH_SOURCE")"/defaults-lgpl-oku3d-shared.sh
# The player decodes and exports through MediaCodec, which FFmpeg reaches
# over JNI. An app starts no programs, so none are built.
FF_CONFIGURE+=" --enable-jni --enable-mediacodec --enable-encoder=h264_mediacodec,hevc_mediacodec"
FF_CONFIGURE+=" --disable-programs --disable-doc --disable-vulkan"
