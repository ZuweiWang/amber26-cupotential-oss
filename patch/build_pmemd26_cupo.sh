#!/usr/bin/env bash
# Build Amber26 pmemd.cuda_SPFP with the cuPotential hooks.
#
# Usage:
#   AMBER_SRC=/path/to/amber26_src CUPO_REPO=/path/to/amber-cupotential CUPO_ROOT=/path/to/cuPotential \
#     ./build_pmemd26_cupo.sh                    # patch (if needed), configure, build
#   ... INSTALL=1 ./build_pmemd26_cupo.sh          # ... and `cmake --install`
#
# Settings (environment):
#   AMBER_SRC   your licensed Amber26 pmemd source tree (pristine, or already patched)  [required]
#   CUPO_REPO   amber-cupotential clone at 155fc36 with amber-cupotential-amber26-port.patch
#               applied (needed only if AMBER_SRC is not yet patched)
#   CUPO_ROOT   cuPotential root with include/cupo/*.h (NVIDIA/cuPotential)                [required]
#   GCC_DIR     gcc <= 14 installation (CUDA 12.x rejects newer)  [directory of the gcc on PATH]
#   CUDA_DIR    CUDA 12.7/12.8 toolkit used to BUILD Amber         [/usr/local/cuda-12.8]
#   BUILD_DIR   build directory                                    [$AMBER_SRC/build_cupo]
#   PREFIX      install prefix                                     [$HOME/pmemd26_cupo]
#   JOBS        parallel build jobs                                [nproc]
#   INSTALL     1 = also run `cmake --install` (builds every pmemd target first)   [0]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${AMBER_SRC:?set AMBER_SRC to the Amber26 pmemd source tree}"
AMBER_SRC="$(cd "$AMBER_SRC" && pwd)"
BUILD_DIR="${BUILD_DIR:-$AMBER_SRC/build_cupo}"
PREFIX="${PREFIX:-$HOME/pmemd26_cupo}"
GCC_DIR="${GCC_DIR:-$(dirname "$(dirname "$(command -v gcc)")")}"
CUDA_DIR="${CUDA_DIR:-/usr/local/cuda-12.8}"
: "${CUPO_ROOT:?set CUPO_ROOT to the cuPotential root (contains include/cupo)}"
JOBS="${JOBS:-$(nproc)}"
INSTALL="${INSTALL:-0}"

die() { echo "ERROR: $*" >&2; exit 1; }

# ---- sanity checks ------------------------------------------------------
[ -f "$AMBER_SRC/src/pmemd/src/runmd.F90" ] || die "$AMBER_SRC does not look like an Amber pmemd source tree"
[ -d "$AMBER_SRC/test" ] || die "$AMBER_SRC/test is missing; Amber's top-level CMakeLists.txt requires it"
[ -x "$GCC_DIR/bin/gcc" ] || die "gcc not found in $GCC_DIR/bin"
gmaj=$("$GCC_DIR/bin/gcc" -dumpversion | cut -d. -f1)
[ "$gmaj" -le 14 ] || die "gcc $gmaj in $GCC_DIR is newer than CUDA 12.x supports (need <= 14)"
[ -x "$CUDA_DIR/bin/nvcc" ] || die "nvcc not found in $CUDA_DIR/bin"
# glibc >= 2.41 vs CUDA 12.7/12.8 rsqrt() declaration clash (see make_cuda_overlay.sh).
glibc=$(ldd --version 2>&1 | awk 'NR==1{print $NF}')   # awk reads all input: no SIGPIPE under pipefail
if [ "$(printf '%s\n' 2.41 "$glibc" | sort -V | sed -n 1p)" = 2.41 ] && \
   ! grep -qE 'rsqrt\(double x\) (noexcept|_NV_RSQRT_SPECIFIER)' "$CUDA_DIR/include/crt/math_functions.h"; then
  die "glibc $glibc conflicts with $CUDA_DIR headers; run ./make_cuda_overlay.sh $CUDA_DIR <dir> and set CUDA_DIR=<dir>"
fi
[ -f "$CUPO_ROOT/include/cupo/dspace.h" ] || die "cuPotential headers not found under $CUPO_ROOT/include/cupo"

# ---- apply the hooks once (upstream patcher + Amber26 port) ---------------
if [ -f "$AMBER_SRC/src/pmemd/src/cuda/cupo_nonbond.cu" ]; then
  echo "== cuPotential hooks already present in $AMBER_SRC; skipping patch"
else
  : "${CUPO_REPO:?AMBER_SRC is not patched yet: set CUPO_REPO to an amber-cupotential clone with the port patch applied}"
  PA="$CUPO_REPO/scripts/patch_amber.py"
  [ -f "$PA" ] || die "$PA not found"
  grep -q "Amber 22, 24 or 26" "$PA" || die "$PA lacks the Amber26 port; run: git -C $CUPO_REPO apply $HERE/amber-cupotential-amber26-port.patch"
  echo "== applying cuPotential hooks with $PA"
  python3 "$PA" --amber-src "$AMBER_SRC" --check || die "anchor check failed (is this a pristine Amber26 tree?)"
  python3 "$PA" --amber-src "$AMBER_SRC" --apply
fi

# ---- configure ----------------------------------------------------------
# Amber's -DCOMPILER=GNU picks gcc/g++/gfortran from PATH (it overrides CMAKE_*_COMPILER),
# so the chosen gcc and CUDA must come first on PATH. Do NOT load the cupotential module here:
# it would put CUDA 13.4 first on PATH; cuPotential's CUDA 13 libraries are only needed at run time.
export PATH="$GCC_DIR/bin:$CUDA_DIR/bin:$PATH"
mkdir -p "$BUILD_DIR"; cd "$BUILD_DIR"
cmake "$AMBER_SRC" -Wno-dev \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" -DCOMPILER=GNU \
  -DMPI=FALSE -DCUDA=TRUE -DCUDA_TOOLKIT_ROOT_DIR="$CUDA_DIR" -DPGM=FALSE \
  -DINSTALL_TESTS=FALSE -DDOWNLOAD_MINICONDA=FALSE -DBUILD_PYTHON=FALSE \
  -DBUILD_PERL=FALSE -DBUILD_GUI=FALSE -DPMEMD_ONLY=TRUE -DCHECK_UPDATES=FALSE \
  -DCUPO_ROOT="$CUPO_ROOT" 2>&1 | tee cmake_cupo.log
grep -q "^CUDA_HOST_COMPILER:FILEPATH=$GCC_DIR/bin/" CMakeCache.txt \
  || die "CUDA host compiler is not $GCC_DIR (see CMakeCache.txt); fix PATH and use a fresh BUILD_DIR"

# ---- build --------------------------------------------------------------
cmake --build . --target pmemd.cuda_SPFP -j "$JOBS" 2>&1 | tee build_cupo.log
BIN="$BUILD_DIR/src/pmemd/src/pmemd.cuda_SPFP"
[ -x "$BIN" ] || die "build finished but $BIN is missing"
echo "== built $BIN"

if [ "$INSTALL" = 1 ]; then
  cmake --build . -j "$JOBS" 2>&1 | tee -a build_cupo.log
  cmake --install . 2>&1 | tee install_cupo.log
  echo "== installed to $PREFIX/bin/pmemd.cuda_SPFP"
fi
