#!/usr/bin/env bash
# Throughput benchmarks: upstream run_benchmark.py on JAC and Factor IX (all cuPotential levels),
# then the enhanced-sampling set. Results: $CUPO_TEST_OUT/bench/{jac,fix}.json, extra.log
# NOTE: performance data obtained with the early-access cuPotential runtime may not be published
# without NVIDIA's permission (cuPotential SLA section 2.12).
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/../config.sh"
B=$CUPO_TEST_OUT/bench; P=$PATCHED_PMEMD; T=$AMBER_TEST_CUDA
RB=${CUPO_REPO:?set CUPO_REPO to an amber-cupotential clone}/benchmarks/run_benchmark.py
mkdir -p "$B"; cd "$B"
python3 "$RB" --pmemd "$P" --parm $T/jac/prmtop --crd $T/jac/inpcrd.equil --nstlim 50000 --work-dir $B/runs_jac --out-json $B/jac.json > $B/jac.log 2>&1; echo "jac rc=$?"
python3 "$RB" --pmemd "$P" --parm $T/FactorIX_NVE/prmtop --crd $T/FactorIX_NVE/inpcrd --nstlim 50000 --work-dir $B/runs_fix --out-json $B/fix.json > $B/fix.log 2>&1; echo "fix rc=$?"
bash "$HERE/bench_extra.sh" "$STOCK_PMEMD" "$P" $B/extra 50000 > $B/extra.log 2>&1; echo "extra rc=$?"
