#!/usr/bin/env bash
# Exact restraint-force tests: Δv(restraint on − off) must match between stock and cuPotential.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/../config.sh"
P=$PATCHED_PMEMD; S=$STOCK_PMEMD
O=$AMBER_TEST_CUDA/npt_ntr_ntt3_oct; F=$CUPO_TEST_OUT/nmrc/force
REF=$CUPO_TEST_OUT/nmrc/ref/rst.stock
rm -rf $F; mkdir -p $F
# Reference coordinates for the positional-restraint case: 50 stock NVT steps from the input
# structure, so the reference differs from the starting coordinates.
if [ ! -f "$REF" ]; then
  mkdir -p "$(dirname "$REF")"; cd "$(dirname "$REF")"
  printf ' ref\n &cntrl\n  ntx=5, irest=1, nstlim=50, ntpr=10, ntwx=0, ntwr=0, cut=8., temp0=300., ig=11, ntc=2, ntf=2, dt=0.002, ntt=3, gamma_ln=1.0,\n /\n' > mdin
  $S -O -i mdin -p $O/prmtop -c $O/inpcrd -o mdout.stock -r rst.stock > so.stock 2>&1 || { echo "reference run failed"; exit 1; }
fi
G1="igr1=168,178,194,201,217, igr2=1559,1578,1600,"
declare -A RST=(
 [dist]=" &rst iat=168,1876, r1=0., r2=0.5, r3=0.5, r4=99., rk2=@K, rk3=@K, /"
 [angle]=" &rst iat=168,1876,2203, r1=0., r2=30., r3=30., r4=180., rk2=@K, rk3=@K, /"
 [torsion]=" &rst iat=164,166,168,174, r1=-180., r2=-60., r3=-60., r4=180., rk2=@K, rk3=@K, /"
 [comdist]=" &rst iat=-1,-1, $G1 r1=0., r2=0.5, r3=0.5, r4=99., rk2=@K, rk3=@K, /"
 [r6av]=" &rst iat=-1,-1, $G1 ir6=1, r1=0., r2=0.5, r3=0.5, r4=99., rk2=@K, rk3=@K, /"
 [comangle]=" &rst iat=-1,-1,-1, $G1 igr3=2197,2203,2223, r1=0., r2=30., r3=30., r4=180., rk2=@K, rk3=@K, /"
 [combined]=" &rst iat=168,1876, r1=0., r2=0.5, r3=0.5, r4=99., rk2=@K, rk3=@K, /
 &rst iat=168,1876,2203, r1=0., r2=30., r3=30., r4=180., rk2=@K, rk3=@K, /
 &rst iat=164,166,168,174, r1=-180., r2=-60., r3=-60., r4=180., rk2=@K, rk3=@K, /"
 [jar]=" &rst iat=168,1876, r2=10., r2a=5., rk2=@K, rk3=@K, /"
 [restramp]=" &rst iat=168,1876, r1=0., r2=0.5, r3=0.5, r4=99., rk2=@K, rk3=@K, /"
 [ntr]=""
)
KON=1.0
for c in dist angle torsion comdist r6av comangle combined jar restramp ntr; do
 for np in 1 4; do
  for st in on off; do
   d=$F/$c.ntpr$np.$st; mkdir -p $d; cd $d; ln -s $O/prmtop; ln -s $O/inpcrd; ln -s $REF ref
   K=$KON; [ $st = off ] && K=0.0
   extra="nmropt=1,"; [ $c = jar ] && extra="nmropt=1, jar=1,"; [ $c = ntr ] && extra="ntr=1, restraint_wt=$( [ $st = on ] && echo 5.0 || echo 0.0 ), restraintmask=':1-167@CA',"
   {
    echo " force test $c"; echo " &cntrl"
    echo "  ntx=5, irest=1, ntc=1, ntf=1, nstlim=4, ntpr=$np, ntwr=4, ntxo=1, dt=0.001, cut=8., ntt=0, $extra"
    echo " /"
    if [ $c != ntr ]; then
      [ $c = jar ] && echo " &wt type='DUMPFREQ', istep1=1 /"
      [ $c = restramp ] && echo " &wt type='REST', istep1=0, istep2=4, value1=0.2, value2=3.0 /"
      echo " &wt type='END' /"; echo " DISANG=disang"; [ $c = jar ] && echo " DUMPAVE=jar.dat"
    fi
   } > mdin
   [ $c != ntr ] && echo "${RST[$c]}" | sed "s/@K/$K/g" > disang
   for e in stock cupo; do exe=$P; [ $e = stock ] && exe=$S
     $exe -O -i mdin -p prmtop -c inpcrd -ref ref -o mdout.$e -r rst.$e > so.$e 2>&1 || echo "FAIL $c ntpr$np $st $e"
   done
  done
 done
done
# Single-step positional-restraint case (no knock-on nonbonded effects): restraint impulse only.
for st in on off; do
  src=$F/ntr.ntpr1.$st; d=$F/ntr.step1.$st; rm -rf $d; cp -a $src $d; cd $d; rm -f rst.* mdout.* so.*
  sed -i 's/nstlim=4, ntpr=1, ntwr=4/nstlim=1, ntpr=1, ntwr=1/' mdin
  for e in stock cupo; do exe=$P; [ $e = stock ] && exe=$S
    $exe -O -i mdin -p prmtop -c inpcrd -ref ref -o mdout.$e -r rst.$e > so.$e 2>&1 || echo "FAIL ntr step1 $st $e"
  done
done
echo ALL DONE
