# Shared settings for every test script. Export these (or edit the defaults) before running.
#
#   STOCK_PMEMD      stock Amber26 pmemd.cuda_SPFP                                     [required]
#   PATCHED_PMEMD    cuPotential-enabled pmemd.cuda_SPFP built with patch/             [required]
#   AMBER_TEST_CUDA  <Amber26 source>/test/cuda (provides the JAC, Factor IX, NFE, GaMD and
#                    npt_ntr_ntt3_oct test systems)                                     [required]
#   CUPO_TEST_OUT    where all outputs go                                [default: ./cupo_test_out]
#   PLUMED_KERNEL    libplumedKernel.so, only needed for the PLUMED cases               [optional]
#   CUPO_REPO        clone of github.com/zhouoh/amber-cupotential, for run_benchmark.py [optional]
#
# The cuPotential runtime must be visible to PATCHED_PMEMD: set CUPO_ROOT and, if your install has
# no build/cuda13_lib directory, CUPO_CUDA13_LIB_DIR (see patch/cupo_env.sh).

: "${STOCK_PMEMD:?set STOCK_PMEMD to the stock Amber26 pmemd.cuda_SPFP}"
: "${PATCHED_PMEMD:?set PATCHED_PMEMD to the cuPotential-enabled pmemd.cuda_SPFP}"
: "${AMBER_TEST_CUDA:?set AMBER_TEST_CUDA to <Amber26 source>/test/cuda}"
export STOCK_PMEMD PATCHED_PMEMD AMBER_TEST_CUDA
export CUPO_TEST_OUT="${CUPO_TEST_OUT:-$PWD/cupo_test_out}"
mkdir -p "$CUPO_TEST_OUT"
if [ -n "${PLUMED_KERNEL:-}" ]; then
  export PLUMED_KERNEL
  export LD_LIBRARY_PATH="$(dirname "$PLUMED_KERNEL")${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
if [ -z "${CUPO_CUDA13_LIB_DIR:-}" ] && [ -n "${CUPO_CUDA_ROOT:-}" ]; then
  export CUPO_CUDA13_LIB_DIR="$CUPO_CUDA_ROOT/lib64"
fi
