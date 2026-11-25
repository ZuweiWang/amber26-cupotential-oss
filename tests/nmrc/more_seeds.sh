#!/usr/bin/env bash
# Extra seeds: umbrella (203-206) and positional-restraint NPT (104, 105). Run after stats.sh.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/../config.sh"
P=$PATCHED_PMEMD; S=$STOCK_PMEMD
OUT=$CUPO_TEST_OUT/nmrc/stats
for s in 203 204 205 206; do
  d=$OUT/oct_umb_$s; mkdir -p $d; cp $OUT/oct_umb_201/disang $d/; ln -sf $(readlink -f $OUT/oct_umb_201/prmtop) $d/prmtop; ln -sf $(readlink -f $OUT/oct_umb_201/inpcrd) $d/inpcrd
  sed "s/ig=201/ig=$s/" $OUT/oct_umb_201/mdin > $d/mdin
done
for s in 104 105; do
  d=$OUT/oct_ntr_npt_s$s; mkdir -p $d; ln -sf $(readlink -f $OUT/oct_ntr_npt/prmtop) $d/prmtop; ln -sf $(readlink -f $OUT/oct_ntr_npt/inpcrd) $d/inpcrd
  sed "s/ig=103/ig=$s/" $OUT/oct_ntr_npt/mdin > $d/mdin
done
for c in oct_umb_203 oct_umb_204 oct_umb_205 oct_umb_206 oct_ntr_npt_s104 oct_ntr_npt_s105; do
  for e in stock cupo; do exe=$P; [ $e = stock ] && exe=$S
    ( cd $OUT/$c; rm -f cv.dat; $exe -O -i mdin -p prmtop -c inpcrd -ref inpcrd -o mdout.$e -r rst.$e -inf mdinfo.$e > so.$e 2>&1; echo "$c $e rc=$?"; [ -f cv.dat ] && mv cv.dat cv.$e )
  done
done
echo ALL DONE
