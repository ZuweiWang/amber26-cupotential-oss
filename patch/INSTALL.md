# Amber26 + cuPotential: patch and build instructions

This adds NVIDIA cuPotential acceleration to Amber26 `pmemd.cuda_SPFP` by porting
[amber-cupotential](https://github.com/zhouoh/amber-cupotential) (written for Amber 22/24) to Amber26.

This repository contains **no Amber source code and no NVIDIA cuPotential code or libraries**. You
need your own licensed Amber26 source tree, and the cuPotential runtime from
[NVIDIA/cuPotential](https://github.com/NVIDIA/cuPotential) under NVIDIA's licence.

## Contents of `patch/`

| File | Purpose |
|---|---|
| `amber-cupotential-amber26-port.patch` | Patch to upstream amber-cupotential (`scripts/patch_amber.py`, `src/cupo_nonbond.cu`) at commit `155fc36` that adds Amber26 support |
| `build_pmemd26_cupo.sh` | Checks prerequisites, applies the hooks, configures and builds |
| `make_cuda_overlay.sh` | Workaround for CUDA 12.8 on glibc ≥ 2.41 (see step 3) |
| `cupo_env.sh` | Run-time environment (`source` it before running) |

## What the port changes

Upstream's design is unchanged:

- **Nonbonded forces** come from cuPotential.
- **Bonded terms**: cuPotential computes them except on energy steps.
- **Whole-step batching**: on steps that can be batched, the integrator runs 8 steps per CUDA-graph
  launch.
- **Fallback**: anything unsupported falls back to stock Amber automatically.

Amber26-specific changes:

1. **Build anchor.** The CMake source-list anchor was generalised; Amber26's list of CUDA sources is
   longer.
2. **GaMD finalize hooks.** Amber26 splits `gti_finalize_force_virial_gamd_` into `…_gamd1_` and
   `…_gamd2_`, and `…_gamd1_` has the net-force line commented out. Upstream's regex patched that
   comment, which broke the build.
   - Hooks are now matched only at the start of a line.
   - Functions whose net-force line is commented out are skipped.
3. **DEGAUSS.**
   - The finish hook is placed after Amber26's new `if (bDEGAUSSActive) … else …` nonbonded block,
     instead of landing inside the `else` branch by chance.
   - Runs with the DEGAUSS force field active now fall back to stock (cuPotential would otherwise
     silently replace it with plain LJ + PME).
4. **Barostats.** Every virial-based barostat now falls back to stock: Berendsen, Amber26's MTTK
   (`barostat=3`) and stochastic cell rescaling. cuPotential provides no virial; upstream only checked
   `barostat=1`. Only the Monte Carlo barostat is accelerated.
5. **Batching exclusions.** Multi-step batching is now disabled when:
   - `ntwlv` (new in Amber26) is set, or
   - `timlim` or `iextpot` is set. Upstream's batched steps skipped the external-potential force, a bug
     that also exists in its Amber24 version.

The patched patcher still passes its anchor check on Amber24.

## Requirements

| Component | Version | Notes |
|---|---|---|
| Amber26 pmemd source | your licensed copy | Must be pristine for the patcher. The top-level `test/` directory must exist (CMake needs it). |
| CUDA toolkit for building | 12.7 or 12.8 | Amber26's CMake accepts only these. |
| Host compiler | gcc ≤ 14 (tested 12.5) | CUDA 12.x rejects newer gcc. |
| CMake | tested 3.31 and 4.3 | |
| cuPotential runtime | 0.3.5 | NVIDIA SLA. Provides `libcupo.so` and needs CUDA 13.4+ runtime libraries plus a matching driver. |
| GPU | sm_75 – sm_120 | As supported by libcupo. |

Amber is built against CUDA 12.x. cuPotential's CUDA 13 libraries are loaded privately at run time
(`RTLD_DEEPBIND`), so the two CUDA versions do not clash.

## 1. Get the cuPotential runtime

```bash
git clone https://github.com/zhouoh/amber-cupotential.git
cd amber-cupotential && git checkout 155fc36
./scripts/fetch_deps.sh --dest ./deps/cuPotential --tag v0.3.5   # downloads under NVIDIA's licence
export CUPO_ROOT=$PWD/deps/cuPotential
```

`fetch_deps.sh` creates `$CUPO_ROOT/build/libcupo.so` and `$CUPO_ROOT/build/cuda13_lib/`. If your
site installs cuPotential differently (e.g. as an environment module), point `CUPO_ROOT` at it. If
the CUDA 13 libraries are not in `$CUPO_ROOT/build/cuda13_lib`, also set `CUPO_CUDA13_LIB_DIR`
(see step 5).

## 2. Apply the port to amber-cupotential and patch Amber26

```bash
cd amber-cupotential
git apply /path/to/this-repo/patch/amber-cupotential-amber26-port.patch
cp -a /path/to/amber26_src /path/to/amber26_cupo_src        # keep a pristine copy
python3 scripts/patch_amber.py --amber-src /path/to/amber26_cupo_src --check   # dry run
python3 scripts/patch_amber.py --amber-src /path/to/amber26_cupo_src --apply   # keeps *.cupo.orig backups
# python3 scripts/patch_amber.py --amber-src /path/to/amber26_cupo_src --revert   # undo
```

`build_pmemd26_cupo.sh` does this step for you when `CUPO_REPO` points at the patched clone.

## 3. Build

### glibc ≥ 2.41 only (Fedora 42+, Ubuntu 25.04+, …)

CUDA 12.8's math headers clash with newer glibc:

```
/usr/include/bits/mathcalls.h(206): error: exception specification is incompatible with that of previous function "rsqrt"
```

This also breaks **stock** Amber26. Newer CUDA versions fix the header, but Amber26's CMake refuses
CUDA ≥ 12.9. `make_cuda_overlay.sh` makes a private symlink copy of the toolkit with a two-line header
fix, and leaves the installed toolkit untouched.

```bash
patch/make_cuda_overlay.sh /usr/local/cuda-12.8 $HOME/cuda-12.8-glibc241
```

### Scripted build

```bash
AMBER_SRC=/path/to/amber26_cupo_src \
CUPO_REPO=/path/to/amber-cupotential \
CUPO_ROOT=/path/to/cuPotential \
GCC_DIR=/path/to/gcc-12 \
CUDA_DIR=$HOME/cuda-12.8-glibc241 \
patch/build_pmemd26_cupo.sh
# -> /path/to/amber26_cupo_src/build_cupo/src/pmemd/src/pmemd.cuda_SPFP
```

The script checks gcc ≤ 14, the CUDA/glibc clash, the cuPotential headers and the `test/` directory.
It applies the hooks if they are missing. After configuring, it verifies that nvcc's host compiler is
the chosen gcc. Leave `CUDA_DIR` at its default (`/usr/local/cuda-12.8`) on glibc < 2.41.

### Manual build

```bash
# Amber's -DCOMPILER=GNU takes gcc/g++/gfortran from PATH and overrides CMAKE_*_COMPILER,
# so gcc <= 14 and the CUDA 12.x toolkit MUST come first on PATH.
export PATH=/path/to/gcc-12/bin:$CUDA_DIR/bin:$PATH
mkdir /path/to/amber26_cupo_src/build_cupo && cd /path/to/amber26_cupo_src/build_cupo
cmake .. -Wno-dev -DCMAKE_INSTALL_PREFIX=$HOME/pmemd26_cupo -DCOMPILER=GNU \
  -DMPI=FALSE -DCUDA=TRUE -DCUDA_TOOLKIT_ROOT_DIR=$CUDA_DIR -DPGM=FALSE \
  -DINSTALL_TESTS=FALSE -DDOWNLOAD_MINICONDA=FALSE -DBUILD_PYTHON=FALSE -DBUILD_PERL=FALSE \
  -DBUILD_GUI=FALSE -DPMEMD_ONLY=TRUE -DCHECK_UPDATES=FALSE -DCUPO_ROOT=$CUPO_ROOT
grep '^CUDA_HOST_COMPILER' CMakeCache.txt    # must point at your gcc <= 14
cmake --build . --target pmemd.cuda_SPFP -j 16
```

Notes:

- `CUPO_ROOT` is used at build time for the headers. It is also compiled in as the last-resort place
  to look for `libcupo.so`.
- Only `pmemd.cuda_SPFP` gets cuPotential. The `cupo_*` code is compiled out for DPFP, MPI and HIP
  (`#if defined(use_SPFP) && !defined(MPI) && !defined(AMBER_PLATFORM_AMD)`). Only the serial SPFP
  build has been compiled and tested.

## 4. Install

The binary finds Amber's own netcdf, blas and lapack libraries through a RUNPATH that points into the
build tree. Choose one of:

- **Use it in place.** Keep the build directory.
- **Full install into a separate prefix:** `INSTALL=1 PREFIX=… build_pmemd26_cupo.sh`, or
  `cmake --build . && cmake --install .`. Don't install over your stock Amber.

## 5. Run

```bash
CUPO_ROOT=/path/to/cuPotential source patch/cupo_env.sh
# only if the CUDA 13 libraries are not in $CUPO_ROOT/build/cuda13_lib:
export CUPO_CUDA13_LIB_DIR=/path/to/cuda-13.x/lib64
pmemd.cuda_SPFP -O -i mdin -p prmtop -c inpcrd -o mdout ...
```

**Always check stdout:**

| Message | Meaning |
|---|---|
| `[cuPotential] Active: … bonded=1, whole_step=1 (chunk=8)` | Full acceleration is available. Batching still only happens when the run allows it. |
| `[cuPotential] Info: Stage 2A bonded fallback to Amber (…)` | Nonbonded forces only (NMR restraints, `ntr=1`, `jar=1`, CHARMM impropers). |
| `[cuPotential] Using stock pmemd.cuda_SPFP (…)` | The input uses an unsupported feature; the run is stock Amber. |
| `[cuPotential] Fallback to stock pmemd.cuda_SPFP (…)` | Start-up failed (library or plan error); the run is stock Amber. A typical cause is the CUDA 13 libraries not being found. |

**Environment variables:**

| Variable | Default | Effect |
|---|---|---|
| `AMBER_USE_CUPO` | 1 | 0 runs stock Amber with the same binary |
| `AMBER_CUPO_SPLITTING` | prolate | Electrostatics method: `prolate` or `ewald` |
| `AMBER_CUPO_BONDED` | 1 | 0 keeps Amber's bonded terms |
| `AMBER_CUPO_WHOLE_STEP` | 1 | 0 disables batching |
| `AMBER_CUPO_CHUNK` | 8 | Steps per CUDA-graph batch (1–64) |
| `CUPO_ROOT`, `CUPO_LIB_PATH`, `CUPO_CUDA13_LIB_DIR` | — | Where `libcupo.so` and the CUDA 13 libraries are found |

**What gets accelerated** (from the code's checks):

| Input | Path |
|---|---|
| PME MD with `ntt=0/3` or the middle scheme; Monte Carlo barostat; SHAKE/SETTLE, `noshakemask`, `ntc=1`; any box shape | full: nonbonded + bonded + batching |
| `nmropt=1` (NMR, umbrella, `&wt` ramps), `ntr=1`, `jar=1` | nonbonded only, one step at a time |
| PLUMED, NFE (`infe=1`) | nonbonded + bonded, one step at a time |
| GaMD/aMD/scaledMD, `barostat=1/3`, stochastic cell rescaling, DEGAUSS, TI, constant pH/E, implicit solvent, minimisation, `ntt=1` | stock fallback |

Two things to watch in mdout:

- **Energy split:** `VDWAALS` shows only the long-range correction, and `EELEC` holds all direct-space
  energy (cuPotential returns one combined direct-space energy). Total potential and total energy are
  correct, but don't analyse the two terms separately.
- **Absolute energies** differ slightly from stock, because the electrostatics are split differently.
  Don't mix stock and cuPotential runs within one GaMD or free-energy calculation.

## 6. Verify your build

```bash
export STOCK_PMEMD=/path/to/stock/pmemd.cuda_SPFP
export PATCHED_PMEMD=/path/to/amber26_cupo_src/build_cupo/src/pmemd/src/pmemd.cuda_SPFP
export AMBER_TEST_CUDA=/path/to/amber26_src/test/cuda
# a) with AMBER_USE_CUPO=0 the build must equal stock exactly (8 cases incl. GaMD/NMR/PLUMED/NFE)
AMBER_USE_CUPO=0 bash tests/run_fallback_tests.sh $STOCK_PMEMD $PATCHED_PMEMD /tmp/cupo_off
# b) with cuPotential on: every case should print "[cuPotential] Active", except MTTK and GaMD ("Using stock")
bash tests/run_fallback_tests.sh $STOCK_PMEMD $PATCHED_PMEMD /tmp/cupo_on
python3 tests/compare_stats.py /tmp/cupo_on
```

Longer statistical validation: see `tests/README.md`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `gcc versions later than 14 are not supported` | gcc ≤ 14 must be first on `PATH`; start from a fresh build directory (the host compiler is cached). |
| `exception specification is incompatible … "rsqrt"` | glibc ≥ 2.41: use `make_cuda_overlay.sh` (step 3). |
| `Error: Untested CUDA version … < 12.9` | Amber26 only accepts CUDA 12.7–12.8 for the build. |
| `add_subdirectory given source "test" which is not an existing directory` | Copy the source tree including the top-level `test/`. |
| `Fallback … dlopen(libnvrtc-builtins.so.13.x) failed` | The CUDA 13 libraries were not found: set `CUPO_CUDA13_LIB_DIR`. |
| Crash under `nsys profile --trace=cuda` | Known upstream issue with the privately loaded CUDA 13 runtime; use `--trace=osrt,nvtx`. |
