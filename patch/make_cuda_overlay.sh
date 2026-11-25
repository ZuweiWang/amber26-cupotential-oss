#!/usr/bin/env bash
# Make a private, glibc>=2.41-compatible view of a CUDA 12.7/12.8 toolkit WITHOUT touching it.
#
# Why: Amber26's CMake accepts only CUDA 12.7-12.8, but those toolkits' crt/math_functions.h
# declare rsqrt()/rsqrtf() without `noexcept`, which clashes with glibc >= 2.41
# (Fedora 42+, Ubuntu 25.04+ ...):
#   error: exception specification is incompatible with that of previous function "rsqrt"
# NVIDIA fixed this in later CUDA releases. This script builds a symlink tree of the toolkit with
# a patched copy of that single header (2 lines gain `noexcept (true)`). The installed toolkit is
# untouched.
#
# Usage: ./make_cuda_overlay.sh [/usr/local/cuda-12.8] [<overlay dir>]
#   then build with CUDA_DIR=<overlay dir> ./build_pmemd26_cupo.sh
set -euo pipefail
SRC="${1:-/usr/local/cuda-12.8}"
OV="${2:-$HOME/cuda-12.8-glibc241}"
[ -x "$SRC/bin/nvcc" ] || { echo "no nvcc in $SRC/bin" >&2; exit 1; }
[ -e "$OV" ] && { echo "$OV already exists; remove it first" >&2; exit 1; }

cp -as "$SRC" "$OV"                       # symlink tree (a few MB)
# nvcc locates its toolkit from its own path, so the driver and its profile must be real files.
for f in bin/nvcc bin/nvcc.profile; do rm "$OV/$f"; cp "$SRC/$f" "$OV/$f"; done
# `include` is an absolute symlink into the original toolkit; point it at the overlay's copy.
if [ -L "$OV/include" ]; then rm "$OV/include"; ln -s targets/x86_64-linux/include "$OV/include"; fi
H="$OV/targets/x86_64-linux/include/crt/math_functions.h"
rm "$H"; cp "$SRC/targets/x86_64-linux/include/crt/math_functions.h" "$H"; chmod u+w "$H"
sed -i -E \
  -e 's/^(extern __DEVICE_FUNCTIONS_DECL__ __device_builtin__ double +rsqrt\(double x\));/\1 noexcept (true);/' \
  -e 's/^(extern __DEVICE_FUNCTIONS_DECL__ __device_builtin__ float +rsqrtf\(float x\));/\1 noexcept (true);/' "$H"
n=$(grep -cE 'rsqrtf?\((double|float) x\) noexcept \(true\);' "$H")
[ "$n" = 2 ] || { echo "header patch did not apply as expected (matched $n of 2)" >&2; exit 1; }
echo "CUDA overlay ready: $OV   (use CUDA_DIR=$OV)"
