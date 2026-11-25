#!/usr/bin/env bash
# Statistical NMR/restraint/constraint runs, stock vs cuPotential (default mode).
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; source "$HERE/../config.sh"
P=$PATCHED_PMEMD; S=$STOCK_PMEMD
O=$AMBER_TEST_CUDA/npt_ntr_ntt3_oct; J=$AMBER_TEST_CUDA/jac
OUT=$CUPO_TEST_OUT/nmrc/stats; mkdir -p $OUT
LG="ntx=5, irest=1, ntc=2, ntf=2, tol=0.00001, dt=0.002, cut=8., ntt=3, gamma_ln=1.0, temp0=300., ntpr=500, ntwr=0,"
NVE1="ntx=5, irest=1, dt=0.001, cut=9., ntt=0, ntpr=100, ntwr=0, ntwx=0, nstlim=100000,"
mk() { local d=$OUT/$1; mkdir -p $d; cat > $d/mdin; if [ $2 = O ]; then ln -sf $O/prmtop $d/prmtop; ln -sf $O/inpcrd $d/inpcrd; else ln -sf $J/prmtop $d/prmtop; ln -sf $J/inpcrd.equil $d/inpcrd; fi; }
mk oct_nvt O <<E
 oct nvt 500 ps (+ NetCDF frames for SHAKE accuracy)
 &cntrl
  $LG nstlim=250000, ntwx=5000, ioutfm=1, ig=101,
 /
E
mk oct_npt O <<E
 oct npt 1 ns
 &cntrl
  $LG nstlim=500000, ntwx=0, ntb=2, ntp=1, barostat=2, mcbarint=100, pres0=1.0, ig=102,
 /
E
mk oct_ntr_npt O <<E
 oct npt + CA positional restraints 500 ps
 &cntrl
  $LG nstlim=250000, ntwx=0, ntb=2, ntp=1, barostat=2, mcbarint=100, pres0=1.0, ig=103,
  ntr=1, restraint_wt=5.0, restraintmask=':1-167@CA',
 /
E
for s in 201 202; do
mk oct_umb_$s O <<E
 oct umbrella: distance + angle + torsion 500 ps
 &cntrl
  $LG nstlim=250000, ntwx=0, nmropt=1, ig=$s,
 /
 &wt type='DUMPFREQ', istep1=50 /
 &wt type='END' /
 DISANG=disang
 DUMPAVE=cv.dat
E
cat > $OUT/oct_umb_$s/disang <<E
 &rst iat=168,945, r1=0., r2=11.0, r3=11.0, r4=99., rk2=2.0, rk3=2.0, /
 &rst iat=168,178,194, r1=0., r2=120., r3=120., r4=180., rk2=10.0, rk3=10.0, /
 &rst iat=166,168,174,176, r1=-30., r2=150., r3=150., r4=330., rk2=5.0, rk3=5.0, /
E
done
mk jac_ntc1_nve J <<E
 jac no SHAKE nve 100 ps dt=1 fs
 &cntrl
  $NVE1 ntc=1, ntf=1, tol=0.000001,
 /
E
mk jac_noshake_nve J <<E
 jac partial SHAKE (noshakemask res 1-20) nve 100 ps dt=1 fs
 &cntrl
  $NVE1 ntc=2, ntf=2, tol=0.000001, noshakemask=':1-20',
 /
E
mk jac_anneal J <<E
 jac TEMP0 ramp 300->350 K over 50 ps, hold 50 ps
 &cntrl
  ntx=5, irest=1, ntc=2, ntf=2, dt=0.002, cut=8., ntt=3, gamma_ln=2.0, temp0=300., ntpr=250, ntwr=0, ntwx=0, nstlim=50000, nmropt=1, ig=104,
 /
 &wt type='TEMP0', istep1=0, istep2=25000, value1=300.0, value2=350.0 /
 &wt type='TEMP0', istep1=25001, istep2=50000, value1=350.0, value2=350.0 /
 &wt type='END' /
E
for c in oct_nvt oct_npt oct_ntr_npt oct_umb_201 oct_umb_202 jac_ntc1_nve jac_noshake_nve jac_anneal; do
  for e in stock cupo; do exe=$P; [ $e = stock ] && exe=$S
    ( cd $OUT/$c; rm -f cv.dat; $exe -O -i mdin -p prmtop -c inpcrd -ref inpcrd -o mdout.$e -r rst.$e -x traj.$e.nc -inf mdinfo.$e > so.$e 2>&1
      echo "$c $e rc=$? $(grep -h '^\[cuPotential\]' so.$e | grep -oE 'bonded=[01], whole_step=[01]|fallback to Amber|Fallback.*' | tr '\n' ' ')"; [ -f cv.dat ] && mv cv.dat cv.$e )
  done
done
echo ALL DONE
