#!/usr/bin/env bash
# NMR/restraint/constraint suite: exact force tests, statistical runs, extra seeds, analysis.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/../config.sh"
N=$CUPO_TEST_OUT/nmrc; mkdir -p $N
bash "$HERE/forcetests.sh" > $N/forcetests.log 2>&1
python3 "$HERE/cmp_force.py" $N/force > $N/force_results.txt 2>&1
bash "$HERE/stats.sh" > $N/stats.log 2>&1
bash "$HERE/more_seeds.sh" > $N/more_seeds.log 2>&1
python3 "$HERE/analyze_nmrc.py" $N/stats > $N/analysis.txt 2>&1
cat $N/force_results.txt $N/analysis.txt
