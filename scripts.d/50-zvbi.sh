#!/bin/bash

SCRIPT_REPO="https://github.com/zapping-vbi/zvbi"
SCRIPT_COMMIT="34bb6f660c5c1bacd4a66cc7b22311e4ca3c1ab5"

ffbuild_depends() {
    echo base
    echo libiconv
}

ffbuild_enabled() {
    # Upstream builds zvbi only for nonfree, since its PDC decoding is
    # GPL-2.0-only. The lgpl-oku3d variants remove that part (see
    # ffbuild_dockerbuild), so the Teletext decoder stays LGPL there.
    [[ $VARIANT == nonfree* || $VARIANT == *oku3d* ]] || return -1
    return 0
}

ffbuild_dockerstage() {
    to_df "RUN --mount=src=${SELF},dst=/stage.sh --mount=src=${SELFCACHE},dst=/cache.tar.xz --mount=src=patches/zvbi,dst=/patches run_stage /stage.sh"
}

ffbuild_dockerbuild() {
    # The lgpl-oku3d variants leave out zvbi's GPL-2-only PDC decoding
    # (src/packet-830.*, src/pdc.*), which the Teletext decoder would
    # otherwise link into an LGPL build.
    if [[ $VARIANT == *oku3d* ]]; then
        for patch in "${FFBUILD_PATCHES:-/patches}"/*.patch; do
            echo "Applying $patch"
            git am < "$patch"
        done
    fi

    ./autogen.sh

    local myconf=(
        --prefix="$FFBUILD_PREFIX"
        --disable-shared
        --enable-static
        --with-pic
        --without-doxygen
        --without-x
        --disable-dvb
        --disable-bktr
        --disable-nls
        --disable-proxy
    )

    if [[ $TARGET == win* || $TARGET == linux* || $TARGET == macos* || $TARGET == android* ]]; then
        myconf+=(
            --host="$FFBUILD_TOOLCHAIN"
        )
    else
        echo "Unknown target"
        return -1
    fi

    # The capture code for TV cards needs thread cancellation, which Bionic
    # lacks; FFmpeg uses only the decoder.
    if [[ $TARGET == android* ]]; then
        myconf+=( --disable-v4l )
    fi

    # A cross build cannot run configure's tests of malloc(0), and the
    # stand-ins it then asks for are no part of the library.
    if [[ $TARGET == android* ]]; then
        export ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes
    fi

    ./configure "${myconf[@]}"
    make -C src -j$(nproc)
    make -C src install DESTDIR="$FFBUILD_DESTDIR"
    make SUBDIRS=. install DESTDIR="$FFBUILD_DESTDIR"
}

ffbuild_configure() {
    echo --enable-libzvbi
}

ffbuild_unconfigure() {
    echo --disable-libzvbi
}
