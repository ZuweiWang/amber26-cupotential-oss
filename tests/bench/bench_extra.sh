#!/usr/bin/env bash
# Enhanced-sampling throughput: true stock Amber26 vs patched (cuPotential on/off).
# Usage: bench_extra.sh <stock_pmemd> <patched_pmemd> <outdir> [nstlim]
set -u
STOCK=$1; PATCHED=$2; OUT=$3; N=${4:-50000}
T=${AMBER_TEST_CUDA:?set AMBER_TEST_CUDA to <Amber26 source>/test/cuda}
# PLUMED case needs PLUMED_KERNEL=/path/to/libplumedKernel.so
mkdir -p "$OUT"
LG="ntx=5, irest=1, ntc=2, ntf=2, tol=0.00001, nstlim=$N, ntpr=$((N/2)), ntwx=0, ntwr=500000, dt=0.002, cut=8., ntt=3, gamma_ln=1.0, temp0=300., ig=12345,"
mk() { local d="$OUT/$1"; mkdir -p "$d"; cat > "$d/mdin"; ln -sf "$2" "$d/prmtop"; ln -sf "$3" "$d/inpcrd"; }
mk jac_langevin $T/jac/prmtop $T/jac/inpcrd.equil <<E
 bench
 &cntrl
  $LG
 /
E
mk jac_nmr $T/jac/prmtop $T/jac/inpcrd.equil <<E
 bench nmr umbrella
 &cntrl
  $LG nmropt=1,
 /
 &wt type='DUMPFREQ', istep1=500 /
 &wt type='END' /
 DISANG=disang
 DUMPAVE=dist.dat
E
echo " &rst iat=5,1500, r1=0.0, r2=12.0, r3=12.0, r4=99.0, rk2=10.0, rk3=10.0, /" > $OUT/jac_nmr/disang
mk jac_plumed $T/jac/prmtop $T/jac/inpcrd.equil <<E
 bench plumed
 &cntrl
  $LG plumed=1, plumedfile='plumed.dat',
 /
E
printf 'd: DISTANCE ATOMS=5,1500\nRESTRAINT ARG=d AT=2.0 KAPPA=500.0\nPRINT ARG=d STRIDE=500 FILE=COLVAR\n' > $OUT/jac_plumed/plumed.dat
mk nfe_pmd $T/nfe/prmtop $T/nfe/inpcrd.1 <<E
 bench nfe pmd
 &cntrl
  igb=0, ntb=1, ntp=0, infe=1, $LG
 /
 &pmd
   output_file = 'pmd.txt'
   output_freq = 500
   cv_file = 'cv.in'
 /
E
cp $T/nfe/pmd/cv.in $OUT/nfe_pmd/
nsday() { grep -A3 'Average timings for last' "$1" | head -3 | grep -oP 'ns/day =\s*\K[\d.]+' | head -1; }
printf "%-14s %12s %12s %12s %9s  %s\n" case stock_bin cupo_off cupo_on speedup mode
for c in jac_langevin jac_nmr jac_plumed nfe_pmd; do
  d=$OUT/$c; declare -A R=()
  for m in stock_bin cupo_off cupo_on; do
    exe=$PATCHED; use=1; [ $m = stock_bin ] && exe=$STOCK; [ $m = cupo_off ] && use=0
    ( cd $d && rm -f dist.dat COLVAR* pmd.txt bck.* && AMBER_USE_CUPO=$use "$exe" -O -i mdin -p prmtop -c inpcrd -o mdout.$m -r restrt.$m -inf mdinfo.$m > stdout.$m 2> stderr.$m )
    R[$m]=$(nsday $d/mdout.$m)
  done
  mode=$(grep -h '^\[cuPotential\]' $d/stdout.cupo_on | sed -E 's/.*(bonded=[01]).*(whole_step=[01]).*/\1 \2/' | head -1)
  printf "%-14s %12s %12s %12s %8.2fx  %s\n" $c ${R[stock_bin]} ${R[cupo_off]} ${R[cupo_on]} $(echo "${R[cupo_on]} / ${R[stock_bin]}" | bc -l) "$mode"
done
