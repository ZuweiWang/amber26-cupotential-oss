# amber26-cupotential

This repository ports [amber-cupotential](https://github.com/zhouoh/amber-cupotential) to **Amber26**.
That project adds [NVIDIA cuPotential](https://github.com/NVIDIA/cuPotential) acceleration to Amber's
`pmemd.cuda_SPFP`, but supports only Amber 22/24. The repository also includes an analysis of which
enhanced-sampling methods cuPotential can accelerate, and test suites to validate a build.

> **No Amber or NVIDIA code is included.** You need your own licensed Amber26 source tree and the
> cuPotential runtime, obtained from NVIDIA under its licence. This repository contains only a patch
> to the Apache-2.0 amber-cupotential sources, build and test scripts, and documentation.

## What's here

| Path | Contents |
|---|---|
| [`patch/INSTALL.md`](patch/INSTALL.md) | **Start here.** Patching, building (including a workaround for CUDA 12.8 on glibc ≥ 2.41), running and troubleshooting |
| `patch/amber-cupotential-amber26-port.patch` | Amber26 support for upstream amber-cupotential at `155fc36` |
| `patch/*.sh` | Build script, CUDA overlay helper, run-time environment |
| [`docs/PORT_AND_ENHANCED_SAMPLING_REPORT.md`](docs/PORT_AND_ENHANCED_SAMPLING_REPORT.md) | Why the Amber24 patch fails on Amber26 and what was fixed; feasibility of accelerating GaMD, aMD, NMR umbrella sampling, NFE/metadynamics, PLUMED and REMD |
| [`tests/`](tests/README.md) | Fallback, thermodynamic, restraint/constraint and throughput test suites, plus figure generation |

## What the port fixes

- **Patch points that no longer match Amber26:**
  - the CMake source list;
  - the split GaMD finalize functions. In one of them the targeted line is commented out, and
    upstream's regex patched the comment, breaking the build.
- **A hook placement that worked only by chance:** the nonbonded hook sits next to Amber26's new
  DEGAUSS `if/else` block. It is now placed deliberately.
- **Silent physics errors, now refused with a stock fallback:**
  - the MTTK barostat and stochastic cell rescaling, which need a virial that cuPotential does not
    provide;
  - the DEGAUSS force field.
- **Multi-step batching disabled where it skipped work:** with `ntwlv`, and with the external-potential
  interface (`iextpot`). The `iextpot` case is a bug that also exists upstream.

## Quick start

```bash
git clone https://github.com/zhouoh/amber-cupotential.git && cd amber-cupotential
git checkout 155fc36 && git apply /path/to/this-repo/patch/amber-cupotential-amber26-port.patch
./scripts/fetch_deps.sh --dest ./deps/cuPotential --tag v0.3.5    # NVIDIA runtime, under NVIDIA's licence
cd /path/to/this-repo
AMBER_SRC=/path/to/amber26_cupo_src CUPO_REPO=/path/to/amber-cupotential \
CUPO_ROOT=/path/to/amber-cupotential/deps/cuPotential GCC_DIR=/path/to/gcc-12 \
patch/build_pmemd26_cupo.sh
```

On glibc ≥ 2.41, first run `patch/make_cuda_overlay.sh` and pass its output as `CUDA_DIR`
(see INSTALL.md).

## Status

- **Fallback behaviour:** with the runtime absent or `AMBER_USE_CUPO=0`, the patched binary produces
  output identical to stock Amber26 in the fallback suite. The suite covers GaMD, NMR, PLUMED and NFE.
- **With the runtime active:** run the test suites on your own system. For performance figures, see
  upstream's published benchmarks.
- **Build scope:** only the serial `pmemd.cuda_SPFP` build is supported and tested. In MPI, DPFP and
  HIP builds the cuPotential code is compiled out (those builds are untested).

## Licence

Apache-2.0 (see `LICENSE` and `NOTICE`), the same as upstream amber-cupotential. Amber and NVIDIA
cuPotential are governed by their own licences and are not distributed here.
