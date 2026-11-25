# amber-cupotential → Amber26: port assessment and enhanced-sampling study

Upstream: github.com/zhouoh/amber-cupotential @ 155fc36 · cuPotential headers v0.3.5 · Amber26 pmemd

> Licensing note: `libcupo.so` is under NVIDIA's early-access SLA. §2.12 forbids disclosing
> benchmark/performance data to third parties without NVIDIA's written permission. This report
> therefore contains no measurements made with the cuPotential runtime; speedups quoted in §2
> are upstream's own published figures.

---

## 1. Can the Amber24 patch be applied to Amber26?

**Mostly yes, but not unmodified.** `patch_amber.py --check` aborts on Amber26 at the first
anchor. A per-anchor scan gives **41/43 anchors matching**:

| Anchor | Amber26 status | Cause |
|---|---|---|
| `CMakeLists:PMEMD_CUDA_CUDA_SOURCES` | **FAIL** | Amber26 appends `kCalculateSA.cu GDel*.cu Geometry.cu pba3DHost.cu Pba.cu` after `kCalculateCoarseGridEnergy.cu` |
| `gti_finalize_force_gamd_` | **FAIL** | Function removed. Replaced by `gti_finalize_force_virial_gamd1_` / `gamd2_`. In `gamd1_` the net-force line is *commented out*; an unanchored regex matches inside the `//` comment and breaks compilation (this broke the first build and is fixed) |
| `gpu_pme_ene_/gpu_pme_force_:finish_end` | matches, **fragile** | Amber26 wraps `kCalculatePMENonbond{Energy,Forces}` in a new `if (bDEGAUSSActive) … else …`. The unanchored regex lands inside the `else` branch. Braces happen to balance, so it compiles and behaves correctly, but only by accident |
| all other 40 | OK | The hooked functions are identical or differ only in ways that don't matter (HIP texture aliases, `barostat==1` → `barostat!=2`) |

All 162 `gpuContext`/`cudaSimulation` fields the `cupo_*.cu` modules use still exist in Amber26.
Header changes are additive (DEGAUSS, GBSA-TFE/GBSA4, HIP texture pointers, TI lambda weights).
The `runmd.F90` insertion context and loop-counter structure are unchanged from Amber24.

### Semantic issues the text anchors don't catch

1. **Barostat gate (real bug on Amber26).** The cupo gate rejects only `barostat == 1`. Amber26
   adds `barostat = 3` (MTTK) and `baro_stochastic = 1` (stochastic cell rescaling), and Amber26
   itself switched every virial check to `barostat != 2`. cuPotential has no virial output
   anywhere in its API, so under MTTK the single-step path would stay active and pressure
   coupling would get a wrong (missing nonbonded) virial. **Fix:** reject `ntp>0 && barostat!=2`.
2. **DEGAUSS force field (new in 26).** cuPotential computes plain LJ + PME. With
   `idegauss=1` it would silently replace the DEGAUSS potential. **Fix:** reject
   `sim.bDEGAUSSActive`. It's set in `pmemd.F90:804`, before `runmd`, so the gate sees it.
3. **`iextpot` external-potential library (pre-existing upstream bug, also affects Amber24).**
   Not in the whole-step batch exclusion list, so batched steps would skip the external force.
   **Fix:** add `iextpot .eq. 0` to the batch condition.
4. **`ntwlv` (new in 26).** Last-velocity output reads Amber's GPU last-velocity buffer, which
   goes stale during a cupo batch. **Fix:** add `ntwlv .eq. 0` to the batch condition.
5. GaMD paths in Amber26 that call the plain `gti_build_nl_list` (igamd 1–5) skip the patch's
   "GaMD active" marker. The C++ gate still catches them through `sim.igamd`, so this is safe.
6. Unchanged and safe: PGM (CPU-only CMake option), GBSA4/TFE (GB → `ntb=0` fallback), LDCR and
   lambda-weight propagation (TI → `ti_mode` fallback), HIP (`if(NOT HIP)` guard already present).

### What was done

`patch/amber-cupotential-amber26-port.patch` (against upstream `155fc36`) contains:

* `scripts/patch_amber.py`: CMake anchor keyed on the closing `)` of `set(PMEMD_CUDA_CUDA_SOURCES …)`;
  a line-anchored direct-space regex that closes the cupo `else` after the whole DEGAUSS
  `if/else`; optional handling of `gti_finalize_force_gamd_` (22/24) or `…_gamd1_/_gamd2_` (26);
  `iextpot`/`ntwlv` batch exclusions.
* `src/cupo_nonbond.cu`: `barostat != 2` gate and a DEGAUSS gate (SFINAE accessor, so it still
  compiles on Amber 22/24).
* The net-force regex is now line-anchored and applied only where a live call exists.

Results: 43/43 anchors match on Amber24 and 44/44 on Amber26. The patched Amber26
`pmemd.cuda_SPFP` builds with CUDA 12.8 / gcc 12.5 (see §3 for the fallback tests).

---

## 2. Can enhanced sampling be accelerated by cuPotential?

### How the integration works

| Tier | What cuPotential does | What stays in Amber | JAC speedup (upstream README, RTX 4090) |
|---|---|---|---|
| **A1** single-step NB | direct + reciprocal NB forces/energies added into Amber's `pForceAccumulator` | bonded, restraints, biases, integrator, host loop | ~1.6× |
| **A2** + bonded (Stage 2A) | bonds/angles/dihedrals/1-4/CMAP via `cupo_tuples`, **non-energy steps only** | NMR/positional restraints must not exist (see below) | ~3.2× |
| **B** whole step (Stage 2B) | integrator + constraints + CUDA-graph batches of 8 steps | nothing per step; Fortran loop skipped | ~4.5× |

Three properties decide which tier a method can use:

* **Per-step energy.** Energy steps run cuPotential with energies on, and bonded terms fall back
  to Amber kernels (Tier A1 only).
* **Where the bias force is applied.** A GPU kernel or a host round-trip on Amber's force
  accumulator works with Tier A. Anything that must run between steps rules out Tier B unless
  it's re-implemented inside the graph.
* **Whether it needs a split force or energy** (dihedral-only, NB-only, per-region) or a virial.
  cuPotential returns only the *total* NB force plus total direct/reciprocal energies, and no virial.

The cuPotential API does make GPU-resident biasing feasible: `dspace_finish`, `kspace_execute`
and `tuples_execute` all write energies to **device** FP64 scalars (graph-capturable, no host
sync), and `tuples_execute` takes a `groups` bitmask, so dihedrals can go to their own force buffer.

### Method by method

| Method | Current upstream behaviour | Feasible today with small changes | Feasible with new GPU code | Blockers |
|---|---|---|---|---|
| **GaMD igamd=1/2/3** (total/dihedral/dual) | Full stock fallback (`gti_build_nl_list_gamd_` marks unsupported, gate rejects `igamd>0`) | **Tier A1.** Amber's GaMD kernel scales the whole `pForceAccumulator`, which already contains cupo NB forces. The dihedral boost lives in Amber's `kBWU_dihe.h` with a device-side `fwgtd`. Energy steps already use Amber bonded terms, so dual boost stays correct. Needs: lift the gate for igamd∈{1,2,3}; keep Stage 2A off | **Tier B**: in-graph ΔV → `fwgt`/`fwgtd` from device energies; dihedrals in their own tuple group; scale; integrate. Equilibration statistics (Vmax/Vmin/Vavg/σ) can be done on device with Welford updates; break batches at `ntave`/output steps | Prolate splitting shifts absolute energies. Compute E/k0 statistics with the same engine; don't reuse a stock `gamd-restart.dat` |
| **GaMD igamd=4/5** (NB / dual-water) | fallback | No: Amber requires `barostat=1` for these (virial) | NB-only scaling is possible in principle: `d_cupo_force` holds pure NB forces on energy steps | Needs a virial, which cuPotential doesn't provide |
| **LiGaMD / Pep-GaMD / PPI-GaMD / SGaMD / GaMD-TI** (igamd 6–32) | fallback | No | Would need per-region NB energy decomposition (several dspace evaluations or energy groups) | `ti_mode`; no region energies in the cupo API |
| **aMD iamd=1/2/3** | fallback | **Tier A1**, same structure as GaMD (`gpu_calculate_and_apply_amd_weights_`) | **Tier B**, same design as GaMD | same caveats |
| **scaledMD** | fallback | **Tier A1/A2** trivially (constant λ scales the force accumulator) | **Tier B**: constant scale folded into the force-accumulate kernel | — |
| **Umbrella sampling via `nmropt=1` / DISANG** | **Tier A1 only** (gate doesn't reject NMR; Stage 2A is disabled because NMR restraints live *inside* Amber's bond work units `kBWU_nmr2/3/4.h`; batching is excluded by `nmropt≠0`) | — | **Highest-value extension.** Add a ~100-line flat-bottom restraint kernel in the cupo graph (same pattern as `kCupoCmapForces_kernel`), so Stage 2A and Tier B can stay on. Allow batching with `nmropt=1` when there's no `&wt` ramp, and break batches at DUMPFREQ/`&wt` change steps | REUS through `pmemd.cuda.MPI` gets nothing: cupo is compiled as stubs under MPI (see below) |
| **Umbrella / steered MD via NFE** (`&pmd`, `&smd`) | Intended as a full fallback, but **the guard never takes effect**: `gpu_setup_shuttle_info` (which marks NFE unsupported) runs inside the first force call, *after* cupo has already initialized at the first neighbor-list build. So NFE actually runs at Tier A2 (the gate message in §3 confirms the gate passes) | **Tier A2 likely safe.** The shuttle moves only the CV atoms and runs after `gpu_pme_force_` returns, by which point cupo forces are already in the accumulator. Image order is frozen while cupo is active, so shuttle indices stay valid. The fallback looks conservative; validate before relying on it | Tier B for simple CVs (distance/angle/torsion/COM) as in-graph kernels | — |
| **Metadynamics, native (NFE ABMD / WT-ABMD / BBMD)** | Tier A2 in practice (same late-guard issue) | **Tier A2**, as for NFE above | Tier B: bias stored on a device grid, updated at hill/flooding intervals (batch boundaries), evaluated in-graph | BBMD/abREMD need MPI |
| **PLUMED** (`plumed=1`) | **Tier A2 active, contrary to the README's "fallback" claim.** The gate never checks `plumed`; only batching is excluded | Already on. Per step: full coordinate D2H (`gpu_download_crd`), PLUMED on CPU, then `gpu_upload_frc_add`, which downloads the *entire* force accumulator, adds on the host with an image remap, and re-uploads | Move only the CV atoms (an NFE-shuttle-style path; PLUMED's DD interface `setAtomsNlocal/setAtomsGatindex` accepts a subset, but Amber must be told the CV atom mask). Tier B is not realistic: PLUMED is a CPU library called every step | The speedup is capped by PCIe + PLUMED CPU time per step. Rough estimate: with ~150 µs/step overhead, JAC goes from ~223+150 to ~70+150 µs, about 1.7×. Heavy CVs reduce that further |
| **REMD-based** (REUS, H-REMD, T-REMD, multi-walker) | stubs: no acceleration | — | Enable cupo in `pmemd.cuda.MPI` for one-GPU-per-replica runs. After every exchange, re-pack positions/velocities (and box for NPT) | Domain-decomposed multi-GPU is out of scope |

### Recommended order of work

1. **Umbrella sampling with `nmropt`**: in-graph restraint kernel + batching with NMR. The
   largest user base, embarrassingly parallel, and the biggest jump (~1.6× → ~4×).
2. **GaMD/aMD igamd/iamd 1–3 at Tier A1** (a gate change only), then Tier B with device-side boost.
3. **NFE at Tier A2**: either validate it (compare CV-atom forces and pmd/abmd output against stock) and document it, or move the NFE marker before the first force call (e.g. into `nfe_on_pmemd_init`) if a real fallback is wanted.
4. **REMD under MPI** for REUS and multi-replica GaMD.
5. **PLUMED subset-transfer** (an Amber-side change that also helps stock Amber).

Validation for every item: single-step force RMSE against stock DPFP, NVE drift, and for biased
methods the bias energy and CV time series compared against stock with the same seed over short
runs. Then the reweighted PMF compared over long runs.

---

## 3. Fallback tests (cuPotential runtime not loaded)

See `tests/run_fallback_tests.sh`. Without `libcupo.so`, the patched binary must behave exactly
like stock Amber26, and it must print the right gate reason for each mode.

The patched `pmemd.cuda_SPFP` builds with CUDA 12.8 and gcc 12.5. The comparison covers every
NSTEP/energy record in mdout, plus auxiliary outputs.

| Test | Result vs stock | cuPotential gate message (patched) |
|---|---|---|
| JAC NVE (200 steps) | identical | passes gate → dlopen fails (no runtime) → stock |
| JAC Langevin (1000) | identical | passes gate → stock |
| JAC NPT MC barostat (1000) | identical | passes gate → stock |
| JAC NPT **MTTK** `barostat=3` (500) | identical | **rejected: virial-based barostat** (new gate) |
| DHFR GaMD dual boost igamd=3 (Amber test settings) | identical, gamd.log identical | rejected: aMD/GaMD |
| JAC + NMR umbrella restraint (1000) | identical, DUMPAVE identical | **passes gate** (would run Tier A1) |
| JAC + PLUMED restraint (500) | identical, COLVAR identical | **passes gate** (would run Tier A2) |
| NFE pmd multi-RMSD umbrella (500) | identical, pmd.txt identical | **passes gate** (would run Tier A2) |

What this does **not** show: correctness or speed with cuPotential actually active. That needs
`libcupo.so` plus the CUDA 13 runtime libraries (upstream `scripts/fetch_deps.sh`), then:
1. upstream `tests/verify_integration.py --pmemd <patched binary>`;
2. this harness with `AMBER_USE_CUPO=1` vs `=0`, expecting a small statistical rather than
   bitwise match (prolate splitting, FP32 integrator);
3. targeted checks for NMR, PLUMED and NFE: restraint/CV time series and per-atom force RMSE vs stock.

The scripts in `tests/` (`validate/`, `nmrc/`, `bench/`) implement these checks; run them on your own
system with your own licensed runtime.
