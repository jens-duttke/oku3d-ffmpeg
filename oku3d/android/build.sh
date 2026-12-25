#!/bin/bash
# Builds the lgpl-oku3d FFmpeg for androidarm64 on an x86_64 Linux host
# (WSL included), from the same stage scripts the Docker targets build
# from:
#
#   ANDROID_NDK_ROOT=... oku3d/android/build.sh androidarm64 lgpl-oku3d-shared 9.1
#
# It needs no image: the NDK brings compiler and system headers, so each
# stage runs in place as in oku3d/macos/build.sh, with the environment of
# oku3d/android/env.sh. The host provides autotools, CMake, Meson, Ninja,
# pkg-config, bison, flex, gperf and nasm.
#
# FFMPEG_COMMIT pins the FFmpeg commit on the branch, and
# FFBUILD_EXTRA_VERSION the date in its version string, so a build made
# after the other targets' release reads the same FFmpeg and names it
# the same way.
#
# OKU3D_ANDROID_SOURCES names a directory of stage sources fetched
# before, one <stage>.tar.gz each, and OKU3D_ANDROID_FFMPEG a local clone
# of FFmpeg; with both the build fetches nothing.
#
# With OKU3D_ANDROID_RESUME=1 a stage whose script is unchanged since it
# last built into the kept work directory is not built again - for the
# iterations of developing this target. A dependency rebuilt underneath
# it is not noticed, so a release builds without it, from scratch.
#
# With OKU3D_ANDROID_LIST=1 it only prints the stages in build order and
# the configure line, without fetching or building.
#
# The archive lands in artifacts/, named like the other targets'.
# The libraries name the work directory and the NDK in the configure line
# they carry, so an archive to publish is built where neither path says
# anything about the machine.

set -eo pipefail
shopt -s globstar
cd "$(dirname "$0")/../.."
REPO_ROOT="$PWD"

source util/vars.sh "$@"
source util/oku3d.sh

[[ $TARGET == android* ]] || { echo "oku3d/android/build.sh builds the Android targets only" >&2; exit 1; }

export TARGET VARIANT ADDINS_STR
export OKU3D_ANDROID_ROOT="${OKU3D_ANDROID_ROOT:-$REPO_ROOT/ffbuild-android}"
LIST_ONLY="${OKU3D_ANDROID_LIST:-}"
RESUME="${OKU3D_ANDROID_RESUME:-}"
STAMPS="$OKU3D_ANDROID_ROOT/stamps"
if [[ -z "$LIST_ONLY" ]]; then
    if [[ -n "$RESUME" ]]; then
        rm -rf "$OKU3D_ANDROID_ROOT"/{bin,src,dest,ffmpeg,ffprefix,pkgroot}
    else
        rm -rf "$OKU3D_ANDROID_ROOT"
    fi
    [[ -x "${ANDROID_NDK_ROOT:-}/ndk-build" ]] || { echo "ANDROID_NDK_ROOT names no NDK" >&2; exit 1; }
    mkdir -p "$OKU3D_ANDROID_ROOT"/{bin,src,prefix/lib} "$STAMPS"
    source oku3d/android/env.sh
fi

# The two helpers the base image puts on PATH for the download recipes.
[[ -n "$LIST_ONLY" ]] || ln -s "$REPO_ROOT/images/base/git-mini-clone.sh" "$OKU3D_ANDROID_ROOT/bin/git-mini-clone"
[[ -n "$LIST_ONLY" ]] || ln -s "$REPO_ROOT/images/base/retry-tool.sh" "$OKU3D_ANDROID_ROOT/bin/retry-tool"
for file in toolchain.cmake cross.meson; do
    [[ -n "$LIST_ONLY" ]] || sed -e "s|@FFBUILD_PREFIX@|$FFBUILD_PREFIX|g" -e "s|@NDK@|$ANDROID_NDK_ROOT|g" \
        -e "s|@API@|$OKU3D_ANDROID_API|g" -e "s|@CC@|$CC|g" "oku3d/android/$file.in" > "$OKU3D_ANDROID_ROOT/$file"
done
# Android has threads and timers in libc itself; what asks for the
# libraries by name gets empty ones.
for lib in pthread rt; do
    [[ -n "$LIST_ONLY" ]] || { rm -f "$FFBUILD_PREFIX/lib/lib$lib.a"; "$AR" rc "$FFBUILD_PREFIX/lib/lib$lib.a"; }
done
# FFmpeg's configure asks for -lstdc++ with OpenMPT. The NDK's compiler
# passes that on as -lc++, which its sysroot answers with the shared
# libc++; found here first, it is the static one.
[[ -n "$LIST_ONLY" ]] || echo 'INPUT(-lc++_static -lc++abi)' > "$FFBUILD_PREFIX/lib/libc++.a"

resolvestage() {
    [[ -d "$1" ]] && local SCRIPTDIR=("$1") || local SCRIPTDIR=(scripts.d/??-"$1")
    if [[ -d "${SCRIPTDIR[0]}" ]]; then
        echo scripts.d/??-"${1}"
    else
        echo scripts.d/??-"${1}.sh"
    fi
}

# The stage scripts behind a stage name: the one script, or every script
# of its directory in order.
stage_scripts() {
    local stage
    stage="$(resolvestage "$1")"
    if [[ -d "$stage" ]]; then
        printf '%s\n' "$stage"/??-*.sh
    else
        printf '%s\n' "$stage"
    fi
}

# The stages a stage depends on, after the policy: none for a stage the
# policy drops or the stage itself disables.
stagedeps() {
    local script
    for script in $(stage_scripts "$1"); do
        (
            SELF="$script"
            source util/dl_functions.sh
            source "$script"
            oku3d_apply_stage_policy
            ffbuild_enabled || exit 0
            ffbuild_depends
        )
    done | sort -u
}

# Run one stage script the way util/run_stage.sh runs it in its layer.
run_stage() {
    local script="$1"
    (
        SELF="$script"
        STAGENAME="$(basename "$script" .sh)"
        source util/dl_functions.sh
        source "$script"
        oku3d_apply_stage_policy
        ffbuild_enabled || exit 0
        if [[ -n "$LIST_ONLY" ]]; then
            echo "stage $script"
            exit 0
        fi

        local stamp
        # The stage and the environment it builds in: a change to either
        # builds it again.
        stamp="$(cat "$script" oku3d/android/env.sh oku3d/android/*.in | sha256sum | cut -d' ' -f1)"
        if [[ -n "$RESUME" && "$(cat "$STAMPS/$STAGENAME" 2>/dev/null)" == "$stamp" ]]; then
            echo "stage $STAGENAME unchanged since its last build, kept"
            exit 0
        fi

        echo "::group::stage $STAGENAME"
        local key patches
        key="$(oku3d_stage_key "$script")"
        patches="$REPO_ROOT/patches/${key##*/}"
        [[ -d "$patches" ]] && export FFBUILD_PATCHES="$patches"

        rm -rf "$FFBUILD_DESTDIR"
        local src="$OKU3D_ANDROID_ROOT/src/$STAGENAME"
        rm -rf "$src"
        mkdir -p "$src"
        cd "$src"
        local recipe fetched="${OKU3D_ANDROID_SOURCES:-}/$STAGENAME.tar.gz"
        recipe="$(ffbuild_dockerdl)"
        if [[ -n "$recipe" && -n "${OKU3D_ANDROID_SOURCES:-}" ]]; then
            if grep -q SCRIPT_COMMIT "$REPO_ROOT/$script"; then
                # The history is only needed where patches are applied to it.
                if [[ -n "${FFBUILD_PATCHES:-}" ]]; then
                    tar -xzf "$fetched"
                else
                    tar -xzf "$fetched" --exclude=.git
                fi
                [[ -d iconv ]] && cd iconv
            fi
        elif [[ -n "$recipe" ]]; then
            # The recipe leaves the shell in the source root, as the
            # download step archives it.
            eval "set -e; $recipe"
        fi

        [[ -n "${STAGE_CFLAGS:-}" ]] && export CFLAGS="$CFLAGS $STAGE_CFLAGS"
        [[ -n "${STAGE_CXXFLAGS:-}" ]] && export CXXFLAGS="$CXXFLAGS $STAGE_CXXFLAGS"
        [[ -n "${STAGE_LDFLAGS:-}" ]] && export LDFLAGS="$LDFLAGS $STAGE_LDFLAGS"
        ffbuild_dockerbuild

        if [[ -d "$FFBUILD_DESTPREFIX" ]]; then
            find "$FFBUILD_DESTDIR" -name "*.la" -delete
            # The C++ stages name GCC's runtime or the shared libc++ in their
            # pkg-config files; the NDK has only libc++, linked statically here.
            find "$FFBUILD_DESTPREFIX" -name "*.pc" -exec sed -i -E 's/-l(stdc\+\+|c\+\+)( |$)/-lc++_static -lc++abi\2/g' {} +
            rm -rf "$FFBUILD_DESTPREFIX"/bin
            cp -a "$FFBUILD_DESTPREFIX"/. "$FFBUILD_PREFIX"/
        fi
        rm -rf "$FFBUILD_DESTDIR" "$src"
        echo "$stamp" > "$STAMPS/$STAGENAME"
        echo "::endgroup::"
    )
}

declare -A BUILT
BUILT_ORDER=()
build_stage() {
    local stage="$1" dep script
    [[ -v BUILT["$stage"] ]] && return 0
    BUILT["$stage"]=1
    BUILT_ORDER+=("$stage")
    for dep in $(stagedeps "$stage"); do
        build_stage "$dep"
    done
    for script in $(stage_scripts "$stage"); do
        run_stage "$script"
    done
}

ENTRYSCRIPT="$(ls -1d scripts.d/* | tail -n 1)"
ENTRY="$(basename "$ENTRYSCRIPT" .sh)"
ENTRY="${ENTRY#??-}"
build_stage "$ENTRY"

# What each built stage asks of FFmpeg's configure, collected the way
# generate.sh collects it for the Docker targets' final image.
get_output() {
    (
        SELF="$1"
        source "$1"
        oku3d_apply_stage_policy
        if ffbuild_enabled; then
            ffbuild_$2 || exit 0
        else
            ffbuild_un$2 || exit 0
        fi
    )
}

source "variants/${TARGET}-${VARIANT}.sh"
for addin in ${ADDINS[*]}; do
    source "addins/${addin}.sh"
done

for stage in "${BUILT_ORDER[@]}"; do
    for script in $(stage_scripts "$stage"); do
        FF_CONFIGURE+=" $(get_output "$script" configure)"
        FF_CFLAGS+=" $(get_output "$script" cflags)"
        FF_CXXFLAGS+=" $(get_output "$script" cxxflags)"
        FF_LDFLAGS+=" $(get_output "$script" ldflags)"
        FF_LDEXEFLAGS+=" $(get_output "$script" ldexeflags)"
        FF_LIBS+=" $(get_output "$script" libs)"
    done
done
FF_CONFIGURE="$(xargs <<< "$FF_CONFIGURE")"
FF_CFLAGS="$(xargs <<< "$FF_CFLAGS")"
FF_CXXFLAGS="$(xargs <<< "$FF_CXXFLAGS")"
FF_LDFLAGS="$(xargs <<< "$FF_LDFLAGS")"
FF_LDEXEFLAGS="$(xargs <<< "${FF_LDEXEFLAGS:-}")"
FF_LIBS="$(xargs <<< "${FF_LIBS:-}")"

if [[ -n "$LIST_ONLY" ]]; then
    echo "configure $FF_CONFIGURE"
    echo "cflags $FF_CFLAGS | ldflags $FF_LDFLAGS | libs $FF_LIBS"
    exit 0
fi

FFMPEG_REPO="${FFMPEG_REPO:-https://github.com/FFmpeg/FFmpeg.git}"
FFMPEG_REPO="${FFMPEG_REPO_OVERRIDE:-$FFMPEG_REPO}"
GIT_BRANCH="${GIT_BRANCH:-master}"
GIT_BRANCH="${GIT_BRANCH_OVERRIDE:-$GIT_BRANCH}"

echo "::group::ffmpeg"
FFPREFIX="$OKU3D_ANDROID_ROOT/ffprefix"
cd "$OKU3D_ANDROID_ROOT"
if [[ -n "${OKU3D_ANDROID_FFMPEG:-}" ]]; then
    git clone --shared --no-checkout "$OKU3D_ANDROID_FFMPEG" ffmpeg
else
    git clone --filter=blob:none --branch="$GIT_BRANCH" "$FFMPEG_REPO" ffmpeg
fi
cd ffmpeg
if [[ -n "${FFMPEG_COMMIT:-}" ]]; then
    git -c advice.detachedHead=false checkout "$FFMPEG_COMMIT"
fi
for patch in "$REPO_ROOT"/patches/ffmpeg/*.patch "$REPO_ROOT"/patches/ffmpeg-android/*.patch; do
    echo "Applying $patch"
    git apply "$patch"
done
# shellcheck disable=SC2086 # the flag lists are word lists, as in build.sh
./configure --prefix="$FFPREFIX" --pkg-config-flags="--static" $FFBUILD_TARGET_FLAGS $FF_CONFIGURE \
    --extra-cflags="$FF_CFLAGS" --extra-cxxflags="$FF_CXXFLAGS" --extra-libs="$FF_LIBS" \
    --extra-ldflags="$FF_LDFLAGS" --extra-ldexeflags="$FF_LDEXEFLAGS" \
    --cc="$CC" --cxx="$CXX" --ar="$AR" --ranlib="$RANLIB" --nm="$NM" --strip="$STRIP" \
    --extra-version="${FFBUILD_EXTRA_VERSION:-$(date +%Y%m%d)}" || { cat ffbuild/config.log; exit 1; }
make -j"$(nproc)" V=1
make install
find "$FFPREFIX/lib" -name '*.so' -type f -exec "$STRIP" --strip-unneeded {} +
echo "::endgroup::"

cd "$REPO_ROOT"
BUILD_NAME="ffmpeg-$("$OKU3D_ANDROID_ROOT/ffmpeg/ffbuild/version.sh" "$OKU3D_ANDROID_ROOT/ffmpeg")-${TARGET}-${VARIANT}${ADDINS_STR:+-}${ADDINS_STR}"
PKGROOT="$OKU3D_ANDROID_ROOT/pkgroot"
mkdir -p "$PKGROOT/$BUILD_NAME" artifacts
package_variant "$FFPREFIX" "$PKGROOT/$BUILD_NAME"
[[ -n "$LICENSE_FILE" ]] && cp "$OKU3D_ANDROID_ROOT/ffmpeg/$LICENSE_FILE" "$PKGROOT/$BUILD_NAME/LICENSE.txt"
tar -C "$PKGROOT" --owner=0 --group=0 --numeric-owner -I "xz -T0" -cf "artifacts/${BUILD_NAME}.tar.xz" "$BUILD_NAME"
echo "artifacts/${BUILD_NAME}.tar.xz"
