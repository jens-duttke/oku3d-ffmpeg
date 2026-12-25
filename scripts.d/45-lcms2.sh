#!/bin/bash

SCRIPT_REPO="https://github.com/mm2/Little-CMS.git"
SCRIPT_COMMIT="ed288c301bd85eaabcb9e1ae0f73540c5f129e1e"

ffbuild_enabled() {
    (( $(ffbuild_ffver) >= 501 )) || return -1
    return 0
}

ffbuild_dockerbuild() {
    mkdir build && cd build

    local myconf=(
        --prefix="$FFBUILD_PREFIX"
        -Ddefault_library=static
        -Dutils=false
    )

    # The fast float and threaded plugins are GPL-3.0-or-later; the
    # lgpl-oku3d variants leave them out rather than rely on nothing
    # calling them.
    if [[ $VARIANT != *oku3d* ]]; then
        myconf+=(
            -Dfastfloat=true
            -Dthreaded=true
        )
    fi

    if [[ $TARGET == win* || $TARGET == linux* || $TARGET == macos* || $TARGET == android* ]]; then
        myconf+=(
            --cross-file="${FFBUILD_MESON_CROSS:-/cross.meson}"
        )
    else
        echo "Unknown target"
        return -1
    fi

    export CFLAGS="$CFLAGS -fpermissive"

    meson setup "${myconf[@]}" ..
    ninja -j$(nproc)
    DESTDIR="$FFBUILD_DESTDIR" ninja install
}

ffbuild_configure() {
    echo --enable-lcms2
}

ffbuild_unconfigure() {
    (( $(ffbuild_ffver) >= 501 )) || return 0
    echo --disable-lcms2
}
