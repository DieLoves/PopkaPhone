#!/bin/bash
# Small PopkaPhone tools for spes, cross-compiled in WSL (the phone has no compiler and, until Wi-Fi is set up,
# no internet for device/devroot.sh). Sysroot: Ubuntu noble arm64 -dev packages of the same versions as on the
# phone (glibc 2.39, libstdc++ 14, libglvnd 1.7), compiler: the Android Clang 12 already used for the kernel.
#
#   bash port/xiaomi-spes/tools/build-arm64-tools.sh sysroot   download the .debs and unpack the sysroot
#   bash port/xiaomi-spes/tools/build-arm64-tools.sh bench     build naomi-venc-bench -> $OUT
#
# Run on the phone (EGL off screen through libhybris; the preload avoids "cannot allocate memory in static
# TLS block" when libhybris dlopens its Android linker late):
#   EGL_PLATFORM=null LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libhybris-common.so.1 ./naomi-venc-bench ...
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PROJECT="$(cd "$HERE/../../.." && pwd)"
SPES="${SPES_HOME:-$HOME/popkaphone-spes}"
R="$SPES/sysroot-noble-arm64"
DEBS="$SPES/sysroot-debs"
OUT="${OUT:-$SPES/tools-arm64}"
CXX="$SPES/clang-r416183b/bin/clang++"

case "${1:-}" in
sysroot)
    # versions as installed on the phone 29.11.2026 (dpkg-query); linux-libc-dev: newest noble
    python3 -I "$HERE/fetch-noble-debs.py" "$DEBS" \
        libc6=2.39-0ubuntu8.12 libc6-dev=2.39-0ubuntu8.12 \
        libgcc-14-dev=14.2.0-4ubuntu2~24.04.1 libstdc++-14-dev=14.2.0-4ubuntu2~24.04.1 \
        libstdc++6=14.2.0-4ubuntu2~24.04.1 libgcc-s1=14.2.0-4ubuntu2~24.04.1 \
        libegl-dev=1.7.0-1build1 libgles-dev=1.7.0-1build1 libglvnd-core-dev=1.7.0-1build1 \
        libgl-dev=1.7.0-1build1 libegl1=1.7.0-1build1 libgles2=1.7.0-1build1 libglvnd0=1.7.0-1build1 \
        'linux-libc-dev=*'
    rm -rf "$R"
    mkdir -p "$R"
    for f in "$DEBS"/*.deb; do dpkg-deb -x "$f" "$R"; done
    # usrmerge: the debs put everything under usr/, the libc.so linker script names /lib/...
    ln -s usr/lib "$R/lib"
    du -sh "$R"
    ;;
bench)
    S="$PROJECT/shell/stream"
    L="$R/usr/lib/aarch64-linux-gnu"
    G="$R/usr/lib/gcc/aarch64-linux-gnu/14"
    mkdir -p "$OUT"
    "$CXX" --target=aarch64-linux-gnu --sysroot="$R" --gcc-toolchain="$R/usr" -fuse-ld=lld \
        -B"$L" -B"$G" -L"$G" -L"$L" -Wl,-rpath-link,"$L" \
        -isystem "$R/usr/include/c++/14" -isystem "$R/usr/include/aarch64-linux-gnu/c++/14" \
        -isystem "$R/usr/include/aarch64-linux-gnu" \
        -Wl,--dynamic-linker=/lib/ld-linux-aarch64.so.1 \
        -std=c++17 -O2 -Wall -DEGL_NO_X11 -DMESA_EGL_NO_X11_HEADERS -I"$S" \
        "$S/venc_bench.cpp" "$S/gralloc_buffer.cpp" "$S/nv12_pack.cpp" "$S/venus_encoder.cpp" \
        -lEGL -lGLESv2 -lpthread -ldl \
        -o "$OUT/naomi-venc-bench"
    ls -l "$OUT/naomi-venc-bench"
    ;;
*)
    echo "usage: $0 sysroot|bench" >&2
    exit 2
    ;;
esac
