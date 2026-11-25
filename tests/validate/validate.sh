#!/usr/bin/env bash
# Long statistical validation: stock Amber26 vs cuPotential modes.
# Usage: validate.sh [outdir]   (default $CUPO_TEST_OUT/validate/out; seeds.sh and make_figures.py expect that)
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/../config.sh"
STOCK=$STOCK_PMEMD
PATCHED=$PATCHED_PMEMD
T=$AMBER_TEST_CUDA; OUT=${1:-$CUPO_TEST_OUT/validate/out}; mkdir -p $OUT
COMMON="ntx=5, irest=1, ntc=2, ntf=2, ntwx=0, ntwr=0, dt=0.002, temp0=300., ig=12345,"
LG="$COMMON tol=0.00001, cut=8., ntt=3, gamma_ln=1.0, ntpr=500,"
mk() { local d="$OUT/$1"; mkdir -p "$d"; cat > "$d/mdin"; ln -sf "$2" "$d/prmtop"; ln -sf "$3" "$d/inpcrd"; }
mk jac_nve $T/jac/prmtop $T/jac/inpcrd.equil <<E
 nve 200 ps
 &cntrl
  $COMMON tol=0.000001, cut=9., ntt=0, ntpr=100, nstlim=100000,
 /
E
mk jac_nvt $T/jac/prmtop $T/jac/inpcrd.equil <<E
 nvt 1 ns
 &cntrl
  $LG nstlim=500000,
 /
E
mk jac_npt $T/jac/prmtop $T/jac/inpcrd.equil <<E
 npt mc 2 ns
 &cntrl
  $LG nstlim=1000000, ntb=2, ntp=1, barostat=2, mcbarint=100, pres0=1.0,
 /
E
mk fix_npt $T/FactorIX_NVE/prmtop $T/FactorIX_NVE/inpcrd <<E
 npt mc 1 ns
 &cntrl
  $LG nstlim=500000, ntb=2, ntp=1, barostat=2, mcbarint=100, pres0=1.0,
 /
E
mk jac_nmr $T/jac/prmtop $T/jac/inpcrd.equil <<E
 nmr umbrella 1 ns
 &cntrl
  $LG nstlim=500000, nmropt=1,
 /
 &wt type='DUMPFREQ', istep1=50 /
 &wt type='END' /
 DISANG=disang
 DUMPAVE=cv.dat
E
echo " &rst iat=5,1500, r1=0.0, r2=12.0, r3=12.0, r4=99.0, rk2=10.0, rk3=10.0, /" > $OUT/jac_nmr/disang
mk jac_plumed $T/jac/prmtop $T/jac/inpcrd.equil <<E
 plumed 500 ps
 &cntrl
  $LG nstlim=250000, plumed=1, plumedfile='plumed.dat',
 /
E
printf 'd: DISTANCE ATOMS=5,1500\nRESTRAINT ARG=d AT=2.0 KAPPA=500.0\nPRINT ARG=d STRIDE=50 FILE=cv.dat\n' > $OUT/jac_plumed/plumed.dat
mk nfe_pmd $T/nfe/prmtop $T/nfe/inpcrd.1 <<E
 nfe pmd 1 ns
 &cntrl
  igb=0, ntb=1, ntp=0, infe=1, $LG nstlim=500000,
 /
 &pmd
   output_file = 'cv.dat'
   output_freq = 50
   cv_file = 'cv.in'
 /
E
cp $T/nfe/pmd/cv.in $OUT/nfe_pmd/
run() { # case mode
  local d=$OUT/$1 m=$2 exe=$PATCHED; local -a env=()
  case $m in
    stock) exe=$STOCK ;;
    nb_prolate) env=(AMBER_CUPO_BONDED=0 AMBER_CUPO_WHOLE_STEP=0) ;;
    full_prolate) env=() ;;
    full_ewald) env=(AMBER_CUPO_SPLITTING=ewald) ;;
  esac
  ( cd $d && rm -f cv.dat bck.* && env "${env[@]}" "$exe" -O -i mdin -p prmtop -c inpcrd -o mdout.$m -r restrt.$m -inf mdinfo.$m > stdout.$m 2> stderr.$m
    echo "$1 $m rc=$? $(grep -h '^\[cuPotential\]' stdout.$m | head -1 | cut -c1-60)"; [ -f cv.dat ] && mv cv.dat cv.$m )
}
for m in stock full_prolate full_ewald; do run jac_nve $m; done
for m in stock full_prolate full_ewald; do run jac_nvt $m; done
for m in stock nb_prolate full_prolate full_ewald; do run jac_npt $m; done
for m in stock full_prolate full_ewald; do run fix_npt $m; done
for c in jac_nmr jac_plumed nfe_pmd; do for m in stock full_prolate; do run $c $m; done; done
echo ALL DONE
