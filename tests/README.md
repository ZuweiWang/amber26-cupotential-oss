# Test suites

All scripts read their settings from `config.sh`. Export these first:

```bash
export STOCK_PMEMD=/path/to/stock/pmemd.cuda_SPFP           # unmodified Amber26
export PATCHED_PMEMD=/path/to/cupo/pmemd.cuda_SPFP          # built with patch/
export AMBER_TEST_CUDA=/path/to/amber26_src/test/cuda       # Amber's own test systems
export CUPO_TEST_OUT=$PWD/cupo_test_out                     # optional, outputs
export PLUMED_KERNEL=/path/to/libplumedKernel.so            # optional, PLUMED cases
export CUPO_REPO=/path/to/amber-cupotential                 # optional, benchmarks only
source ../patch/cupo_env.sh                                 # cuPotential runtime (CUPO_ROOT ...)
```

| Suite | Command | What it checks |
|---|---|---|
| Fallback / gate | `run_fallback_tests.sh $STOCK_PMEMD $PATCHED_PMEMD <outdir>` | 8 short cases (NVE, Langevin, Monte Carlo and MTTK barostats, GaMD, NMR umbrella, PLUMED, NFE). With `AMBER_USE_CUPO=0` the output must be identical to stock. With cuPotential on, `compare_stats.py <outdir>` gives a first statistical look. |
| Thermodynamics | `validate/validate.sh`, then `validate/seeds.sh`; `validate/analyze.py $CUPO_TEST_OUT/validate/out` | 0.2–2 ns runs: NVE drift, NVT temperature/energy, NPT density (prolate, ewald, nonbonded only), and NMR/PLUMED/NFE restraint distributions, with block or seed error bars |
| Restraints and constraints | `nmrc/run_all.sh` | Exact restraint-force tests (restraint on vs off, 10 restraint types, 1- and 4-step), SHAKE/SETTLE accuracy, `noshakemask`, `ntc=1`, `&wt TEMP0` ramps, truncated-octahedron NPT, and multi-seed umbrella sampling |
| Throughput | `bench/run_benchmarks.sh` | Upstream `run_benchmark.py` on JAC and Factor IX at every cuPotential level, plus enhanced-sampling throughput |
| Figures | `make_figures.py` | Seven summary figures and `results.json` from all of the above, written to `$CUPO_TEST_OUT/figures` |

Notes:

- **Runtimes.** The full suites take about 1–2 GPU-hours on a current workstation GPU.
- **Seeds.** Single trajectories underestimate the uncertainty of slow protein motions. For restraint
  distributions, judge agreement across seeds (`seeds.sh`, `more_seeds.sh`), not from one run's block
  errors.
- **Do not publish your numbers.** Performance or benchmark data obtained with the early-access
  cuPotential runtime may not be published without NVIDIA's written permission (cuPotential SLA
  §2.12).
