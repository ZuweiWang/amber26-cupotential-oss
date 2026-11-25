#!/usr/bin/env bash
# Run stock Amber26 pmemd.cuda_SPFP and the cuPotential-patched build on identical inputs
# and compare per-step energy records (timing lines excluded).
# Usage: run_fallback_tests.sh <stock_pmemd> <patched_pmemd> <outdir>
set -u
STOCK=$1; PATCHED=$2; OUT=$3
T=${AMBER_TEST_CUDA:?set AMBER_TEST_CUDA to <Amber26 source>/test/cuda}
# Optional: PLUMED_KERNEL=/path/to/libplumedKernel.so for the plumed_restr case.
[ -n "${PLUMED_KERNEL:-}" ] && export LD_LIBRARY_PATH="$(dirname "$PLUMED_KERNEL")${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
# cuPotential installs without build/cuda13_lib need CUPO_CUDA13_LIB_DIR (see patch/cupo_env.sh).
if [ -n "${CUPO_CUDA_ROOT:-}" ] && [ -z "${CUPO_CUDA13_LIB_DIR:-}" ]; then
  export CUPO_CUDA13_LIB_DIR=$CUPO_CUDA_ROOT/lib64
fi
mkdir -p "$OUT"
mk() { # name prmtop inpcrd  (mdin read from stdin)
  local d="$OUT/$1"; mkdir -p "$d"; cat > "$d/mdin"; ln -sf "$2" "$d/prmtop"; ln -sf "$3" "$d/inpcrd"; }

mk jac_nve        $T/jac/prmtop $T/jac/inpcrd.equil <<E
 jac nve
 &cntrl
   ntx=7, irest=1, ntc=2, ntf=2, tol=0.0000001, nstlim=200, ntpr=20, ntwr=0, ntwx=0,
   dt=0.002, cut=9., ntt=0, ig=71277,
 /
 &ewald nfft1=64,nfft2=64,nfft3=64,netfrc=0, /
E
mk jac_langevin   $T/jac/prmtop $T/jac/inpcrd.equil <<E
 jac langevin
 &cntrl
   ntx=5, irest=1, ntc=2, ntf=2, nstlim=1000, ntpr=100, ntwr=0, ntwx=0,
   dt=0.002, cut=8., ntt=3, gamma_ln=1.0, temp0=300., ig=12345,
 /
E
mk jac_mcbaro     $T/jac/prmtop $T/jac/inpcrd.equil <<E
 jac npt mc barostat
 &cntrl
   ntx=5, irest=1, ntc=2, ntf=2, nstlim=1000, ntpr=100, ntwr=0, ntwx=0,
   dt=0.002, cut=8., ntt=3, gamma_ln=1.0, temp0=300., ig=12345,
   ntb=2, ntp=1, barostat=2, mcbarint=100, pres0=1.0,
 /
E
mk jac_mttk       $T/jac/prmtop $T/jac/inpcrd.equil <<E
 jac npt mttk (amber26 barostat=3)
 &cntrl
   ntx=5, irest=1, ntc=2, ntf=2, nstlim=500, ntpr=50, ntwr=0, ntwx=0,
   dt=0.002, cut=8., ntt=3, gamma_ln=1.0, temp0=300., ig=12345,
   ntb=2, ntp=1, barostat=3, pres0=1.0, taup=1.0,
 /
E
mk gamd_dual      $T/gamd/dhfr_pme/prmtop $T/gamd/dhfr_pme/md12.x <<E
 gamd dual boost (Amber test-suite settings, Run.pme.gamd3)
 &cntrl
  imin=0,irest=1,ntx=5, nstlim=25,dt=0.002, ntc=2,ntf=2,tol=0.000001,
  temp0=300.0,iwrap=1, cut=8.0, ntb=1, ntpr=1, ntwx=0,ntwr=0, ntt=0,ioutfm=0,ig=2221,
  igamd = 3, iE = 1, irest_gamd = 0, ntcmd = 10, nteb = 10, ntave = 5,
  ntcmdprep = 5, ntebprep = 5, sigma0P = 6.0, sigma0D = 6.0,
 /
E
mk nmr_umbrella   $T/jac/prmtop $T/jac/inpcrd.equil <<E
 jac with umbrella distance restraint
 &cntrl
   ntx=5, irest=1, ntc=2, ntf=2, nstlim=1000, ntpr=100, ntwr=0, ntwx=0,
   dt=0.002, cut=8., ntt=3, gamma_ln=1.0, temp0=300., ig=12345, nmropt=1,
 /
 &wt type='DUMPFREQ', istep1=10 /
 &wt type='END' /
 DISANG=disang
 DUMPAVE=dist.dat
 LISTOUT=POUT
E
cat > "$OUT/nmr_umbrella/disang" <<E
 &rst iat=5,1500, r1=0.0, r2=12.0, r3=12.0, r4=99.0, rk2=10.0, rk3=10.0, /
E

mk plumed_restr   $T/jac/prmtop $T/jac/inpcrd.equil <<E
 jac with plumed harmonic restraint
 &cntrl
   ntx=5, irest=1, ntc=2, ntf=2, nstlim=500, ntpr=50, ntwr=0, ntwx=0,
   dt=0.002, cut=8., ntt=3, gamma_ln=1.0, temp0=300., ig=12345,
   plumed=1, plumedfile='plumed.dat',
 /
E
cat > "$OUT/plumed_restr/plumed.dat" <<E
d: DISTANCE ATOMS=5,1500
RESTRAINT ARG=d AT=2.0 KAPPA=500.0
PRINT ARG=d STRIDE=10 FILE=COLVAR
E
mk nfe_pmd        $T/nfe/prmtop $T/nfe/inpcrd.1 <<E
 nfe pmd umbrella (multi-rmsd) with langevin
 &cntrl
  igb=0, ntx=5, irest=1, ntb=1, ntp=0, temp0=300.0, ntt=3, gamma_ln=1.0,
  ntf=2, ntc=2, tol=0.00001, cut=8.0, dt=0.002, ig=71277,
  ntpr=50, ntwx=0, ntwr=0, nstlim=500, infe=1,
 /
 &pmd
   output_file = 'pmd.txt'
   output_freq = 10
   cv_file = 'cv.in'
 /
E
cp $T/nfe/pmd/cv.in "$OUT/nfe_pmd/cv.in"

for t in jac_nve jac_langevin jac_mcbaro jac_mttk gamd_dual nmr_umbrella plumed_restr nfe_pmd; do
  d="$OUT/$t"
  for which in stock patched; do
    exe=$STOCK; [ $which = patched ] && exe=$PATCHED
    ( cd "$d" && rm -f gamd.log dist.dat COLVAR pmd.txt && "$exe" -O -i mdin -p prmtop -c inpcrd -o mdout.$which -r restrt.$which -inf mdinfo.$which \
        > stdout.$which 2> stderr.$which; echo $? > rc.$which
      for f in dist.dat gamd.log COLVAR pmd.txt; do [ -f $f ] && mv $f ${f%%.*}.$which; done ) 
  done
  ext() { grep -E "^ (NSTEP|Etot|BOND|1-4 NB|EELEC|EHBOND|EKCMT|VOLUME|Density|EAMD|EGAMD|NMR|Ewald)" "$1" | grep -v "Etot   =.*RMS" ; }
  r1=$(cat $d/rc.stock); r2=$(cat $d/rc.patched)
  if diff -q <(ext $d/mdout.stock) <(ext $d/mdout.patched) >/dev/null && [ "$r1" = 0 ] && [ "$r2" = 0 ]; then
    res=IDENTICAL; else res="DIFFERENT (rc stock=$r1 patched=$r2)"; fi
  for f in dist gamd COLVAR pmd; do [ -f $d/$f.stock ] && { cmp -s $d/$f.stock $d/$f.patched && res="$res, $f.dat identical" || res="$res, $f.dat DIFFERS"; }; done
  gate=$(grep -h "^\[cuPotential\]" $d/stdout.patched $d/mdout.patched 2>/dev/null | head -2 | tr '\n' ' ')
  printf "%-14s %s\n               gate: %s\n" "$t" "$res" "${gate:-<no cuPotential message>}"
done
