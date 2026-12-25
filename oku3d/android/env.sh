#!/bin/bash
# The build environment of the androidarm64 target - what the Docker
# image of a Linux target sets with ENV, set here for a cross build on
# an x86_64 Linux host with the Linux NDK. Sourced by
# oku3d/android/build.sh with OKU3D_ANDROID_ROOT pointing at the work
# directory and ANDROID_NDK_ROOT at the NDK.

export OKU3D_ANDROID_API=29
OKU3D_ANDROID_TRIPLE=aarch64-linux-android
OKU3D_ANDROID_TOOLCHAIN="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64"
export PATH="$OKU3D_ANDROID_ROOT/bin:$OKU3D_ANDROID_TOOLCHAIN/bin:$PATH"

export FFBUILD_TOOLCHAIN="$OKU3D_ANDROID_TRIPLE"
export FFBUILD_CROSS_PREFIX=""
export FFBUILD_RUST_TARGET=aarch64-linux-android
export FFBUILD_PREFIX="$OKU3D_ANDROID_ROOT/prefix"
export FFBUILD_DESTDIR="$OKU3D_ANDROID_ROOT/dest"
export FFBUILD_DESTPREFIX="$FFBUILD_DESTDIR$FFBUILD_PREFIX"
export FFBUILD_CMAKE_TOOLCHAIN="$OKU3D_ANDROID_ROOT/toolchain.cmake"
export FFBUILD_MESON_CROSS="$OKU3D_ANDROID_ROOT/cross.meson"
export FFBUILD_TARGET_FLAGS="--pkg-config=pkg-config --enable-cross-compile --target-os=android --arch=aarch64 --cpu=armv8-a --sysroot=$OKU3D_ANDROID_TOOLCHAIN/sysroot"

export PKG_CONFIG=pkg-config
export PKG_CONFIG_LIBDIR="$FFBUILD_PREFIX/lib/pkgconfig:$FFBUILD_PREFIX/share/pkgconfig"
unset PKG_CONFIG_PATH

export CC="$OKU3D_ANDROID_TRIPLE$OKU3D_ANDROID_API-clang"
export CXX="$CC++"
export LD=ld.lld AR=llvm-ar RANLIB=llvm-ranlib NM=llvm-nm STRIP=llvm-strip

COMMON_FLAGS="-O2 -pipe -fstack-protector-strong"
export CFLAGS="-I$FFBUILD_PREFIX/include $COMMON_FLAGS -fPIC -DPIC -D_FORTIFY_SOURCE=2"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-L$FFBUILD_PREFIX/lib $COMMON_FLAGS"
export STAGE_CFLAGS="-fvisibility=hidden"
export STAGE_CXXFLAGS="-fvisibility=hidden"
