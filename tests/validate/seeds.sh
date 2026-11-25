#!/usr/bin/env bash
# NMR umbrella: 4 extra seeds per engine, 1 ns each.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/../config.sh"
P=$PATCHED_PMEMD; S=$STOCK_PMEMD
src=$CUPO_TEST_OUT/validate/out/jac_nmr
for seed in 1001 2002 3003 4004; do
  d=$CUPO_TEST_OUT/validate/seeds/s$seed; mkdir -p $d; cd $d
  ln -sf $src/prmtop; ln -sf $(readlink -f $src/inpcrd) inpcrd; cp $src/disang .
  sed "s/ig=12345/ig=$seed/" $src/mdin > mdin
  for m in stock full_prolate; do exe=$P; [ $m = stock ] && exe=$S
    rm -f cv.dat; $exe -O -i mdin -p prmtop -c inpcrd -o mdout.$m -r rst.$m -inf mdinfo.$m > so.$m 2>&1; echo "s$seed $m rc=$?"; mv cv.dat cv.$m
  done
done
echo ALL DONE
