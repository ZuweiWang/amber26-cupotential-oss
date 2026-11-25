# Source this before running the cuPotential-enabled pmemd.cuda_SPFP:
#   CUPO_ROOT=/path/to/cuPotential source patch/cupo_env.sh
#
# The binary looks for libcupo.so under $CUPO_ROOT/build and for the CUDA 13 runtime libraries
# (libcudart.so.13, libnvrtc.so.13, libnvrtc-builtins.so.13.*, libnvJitLink.so.13, libcufft.so.12)
# in $CUPO_ROOT/build/cuda13_lib (layout created by upstream scripts/fetch_deps.sh).
# If your installation keeps those libraries elsewhere (e.g. a CUDA 13.4 toolkit's lib64),
# set CUPO_CUDA13_LIB_DIR; otherwise the binary fails to load them and silently runs stock Amber.
# Do not put CUDA 13 libraries on LD_LIBRARY_PATH globally.
: "${CUPO_ROOT:?set CUPO_ROOT to the cuPotential root}"
export CUPO_ROOT
if [ -z "${CUPO_CUDA13_LIB_DIR:-}" ] && [ ! -d "$CUPO_ROOT/build/cuda13_lib" ]; then
  if [ -n "${CUDA13_HOME:-}" ]; then
    export CUPO_CUDA13_LIB_DIR="$CUDA13_HOME/lib64"
  else
    echo "warning: no $CUPO_ROOT/build/cuda13_lib; set CUPO_CUDA13_LIB_DIR (or CUDA13_HOME)" >&2
  fi
fi
# Defaults; uncomment to change.
# export AMBER_USE_CUPO=1            # 0 = run stock Amber with the same binary
# export AMBER_CUPO_SPLITTING=prolate
