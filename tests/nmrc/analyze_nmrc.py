#!/usr/bin/env python3
"""Analysis of $CUPO_TEST_OUT/nmrc/stats (stock vs cuPotential).  Usage: analyze_nmrc.py <statsdir>

Needs AMBER_TEST_CUDA=<Amber26 source>/test/cuda for the topologies."""
import math, re, sys, pathlib, statistics as st
import numpy as np
from scipy.io import netcdf_file

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import prmtop_tool as P

import os
_T = os.environ["AMBER_TEST_CUDA"]
OCT = f"{_T}/npt_ntr_ntt3_oct/prmtop"
JAC = f"{_T}/jac/prmtop"


# ---------- mdout records / statistics ----------
def records(mdout):
    txt = pathlib.Path(mdout).read_text(errors="replace").split("A V E R A G E S")[0]
    recs = []
    for blk in re.split(r"\n(?= NSTEP =)", txt)[1:]:
        d = {}
        for k, v in re.findall(r"([A-Za-z][A-Za-z0-9 \-()]*?)\s*=\s*(-?\d+\.\d+|-?\d+)", blk[:1200]):
            d.setdefault(k.strip(), float(v))
        if "NSTEP" in d and "TEMP(K)" in d:
            recs.append(d)
    return recs


def block(x, nb=10, skip=0.1):
    x = list(x)[int(len(x) * skip):]
    n = len(x) // nb
    means = [st.mean(x[i * n:(i + 1) * n]) for i in range(nb)]
    return st.mean(x), st.stdev(means) / math.sqrt(nb), st.pstdev(x)


def cmp(label, a, b):
    z = (b[0] - a[0]) / math.hypot(a[1], b[1])
    flag = "  <-- |z|>3" if abs(z) > 3 else ""
    return (f"   {label:10s} stock {a[0]:12.4f} ± {a[1]:7.4f}   cupo {b[0]:12.4f} ± {b[1]:7.4f}"
            f"   Δ {b[0] - a[0]:+9.4f}  z {z:+5.2f}{flag}")


def drift_per_ns(recs):
    t = [r["TIME(PS)"] for r in recs]; e = [r["Etot"] for r in recs]
    tm, em = st.mean(t), st.mean(e)
    return 1000 * sum((a - tm) * (b - em) for a, b in zip(t, e)) / sum((a - tm) ** 2 for a in t)


# ---------- old-format (pre-Amber7) prmtop, just enough for H bonds ----------
def read_old_prmtop(path):
    lines = open(path).read().splitlines()
    i = 0
    if len(lines[0].split()) != 12 or not all(t.lstrip("-").isdigit() for t in lines[0].split()):
        i = 1  # title line
    def ints(n):
        nonlocal i
        out = []
        while len(out) < n:
            s = lines[i]; i += 1
            out += [int(s[k:k + 6]) for k in range(0, len(s.rstrip()), 6)]
        return out
    def floats(n):
        nonlocal i
        out = []
        while len(out) < n:
            s = lines[i]; i += 1
            out += [float(s[k:k + 16]) for k in range(0, len(s.rstrip()), 16)]
        return out
    def strs(n):
        nonlocal i
        out = []
        while len(out) < n:
            s = lines[i]; i += 1
            out += [s[k:k + 4].strip() for k in range(0, len(s), 4) if s[k:k + 4].strip() or k + 4 <= len(s)]
        return out[:n]
    p = ints(30)
    natom, ntypes, nbonh, mbona, ntheth, mtheta, nphih, mphia, nhparm, nparm, nnb, nres = p[:12]
    nbona, ntheta, nphia, numbnd, numang, nptra, natyp = p[12:19]
    names = strs(natom); floats(natom); mass = floats(natom); ints(natom); ints(natom)
    ints(ntypes * ntypes); labres = strs(nres); ipres = ints(nres)
    floats(numbnd); req = floats(numbnd); floats(numang); floats(numang)
    floats(nptra); floats(nptra); floats(nptra); floats(natyp)
    floats(ntypes * (ntypes + 1) // 2); floats(ntypes * (ntypes + 1) // 2)
    bonh = ints(3 * nbonh)
    return dict(natom=natom, ipres=ipres, labres=labres, req=req, bonh=bonh, names=names)


def hbonds(prm, modern):
    if modern:
        d = P.read(prm)
        bonh, req, ipres, labres = (d["BONDS_INC_HYDROGEN"], d["BOND_EQUIL_VALUE"],
                                    d["RESIDUE_POINTER"], d["RESIDUE_LABEL"])
        natom = len(d["ATOM_NAME"])
    else:
        d = read_old_prmtop(prm)
        bonh, req, ipres, labres, natom = d["bonh"], d["req"], d["ipres"], d["labres"], d["natom"]
    res_of = np.zeros(natom, int)
    bounds = list(ipres) + [natom + 1]
    for r in range(len(ipres)):
        res_of[bounds[r] - 1:bounds[r + 1] - 1] = r + 1
    b = np.array(bonh).reshape(-1, 3)
    i, j = b[:, 0] // 3, b[:, 1] // 3
    r0 = np.array(req)[b[:, 2] - 1]
    water = np.array([labres[res_of[a] - 1] in ("WAT", "HOH", "TP3") for a in i])
    return i, j, r0, water, res_of


def rel_dev(x, i, j, r0):
    return np.abs(np.linalg.norm(x[:, i] - x[:, j], axis=-1) - r0) / r0


out = pathlib.Path(sys.argv[1])

# ---------- per-case thermodynamics ----------
for c in sorted(p.name for p in out.iterdir() if p.is_dir()):
    d = out / c
    if not ((d / "mdout.stock").exists() and (d / "mdout.cupo").exists()):
        print(f"== {c}: incomplete"); continue
    R = {e: records(d / f"mdout.{e}") for e in ("stock", "cupo")}
    print(f"== {c}   records stock={len(R['stock'])} cupo={len(R['cupo'])}")
    if c == "jac_anneal":
        for lo, hi, lab in ((0, 50, "ramp 0-50 ps"), (60, 100, "hold 60-100 ps")):
            for e in ("stock", "cupo"):
                t0 = R[e][0]["TIME(PS)"]
                T = [r["TEMP(K)"] for r in R[e] if lo <= r["TIME(PS)"] - t0 < hi]
                print(f"   {lab:15s} {e:5s} mean T {st.mean(T):7.2f}  (n={len(T)})")
        continue
    keys = ["TEMP(K)", "EPtot"]
    if "nve" in c:
        keys = ["TEMP(K)", "Etot"]
    if "Density" in R["stock"][0]:
        keys.append("Density")
    if R["stock"][0].get("RESTRAINT", 0) or R["stock"][-1].get("RESTRAINT", 0):
        keys.append("RESTRAINT")
    for k in keys:
        print(cmp(k, block([r[k] for r in R["stock"]]), block([r[k] for r in R["cupo"]])))
    if "nve" in c:
        for e in ("stock", "cupo"):
            print(f"   Etot drift {e:5s} {drift_per_ns(R[e]):+8.2f} kcal/mol/ns   Etot σ {st.pstdev([r['Etot'] for r in R[e]]):.3f}")

# ---------- umbrella CVs pooled over seeds ----------
umb = sorted(out.glob("oct_umb_*"))
if umb:
    print("== umbrella CVs (dist 168-945 Å @11, angle 168-178-194 ° @120, torsion psi11 ° @150), 2 seeds pooled")
    for col, lab in ((1, "distance"), (2, "angle"), (3, "torsion")):
        for e in ("stock", "cupo"):
            per_seed, allv = [], []
            for d in umb:
                f = d / f"cv.{e}"
                if not f.exists():
                    continue
                v = np.loadtxt(f)[:, col]
                if lab == "torsion":
                    v = np.where(v < -30, v + 360, v)
                v = v[len(v) // 10:]
                per_seed.append(v.mean()); allv.append(v)
            if allv:
                a = np.concatenate(allv)
                print(f"   {lab:8s} {e:5s} mean {a.mean():8.3f}  σ {a.std():7.3f}   seeds: "
                      + ", ".join(f"{m:.3f}" for m in per_seed))

# ---------- SHAKE / SETTLE accuracy (octahedral NVT trajectory) ----------
traj = {e: out / "oct_nvt" / f"traj.{e}.nc" for e in ("stock", "cupo")}
if all(t.exists() for t in traj.values()):
    i, j, r0, water, _ = hbonds(OCT, modern=True)
    print("== SHAKE/SETTLE accuracy, oct_nvt frames (|r-r0|/r0 over all frames)")
    for e, t in traj.items():
        with netcdf_file(str(t), "r", mmap=False) as nc:
            x = np.array(nc.variables["coordinates"][:], dtype=np.float64)
        dv = rel_dev(x, i, j, r0)
        for lab, m in (("water", water), ("solute X-H", ~water)):
            dd = dv[:, m]
            print(f"   {e:5s} {lab:10s} frames={x.shape[0]:3d}  rms {np.sqrt((dd**2).mean()):.2e}  max {dd.max():.2e}")

# ---------- noshakemask honoured? (JAC, residues 1-20 unconstrained) ----------
ns = out / "jac_noshake_nve"
if (ns / "rst.stock").exists() and (ns / "rst.cupo").exists():
    i, j, r0, water, res_of = hbonds(JAC, modern=False)
    free = res_of[i] <= 20
    print("== noshakemask=':1-20' (X-H bonds in residues 1-20 should be FREE, others constrained)")
    for e in ("stock", "cupo"):
        with netcdf_file(str(ns / f"rst.{e}"), "r", mmap=False) as nc:
            x = np.array(nc.variables["coordinates"][:], dtype=np.float64)[None]
        dv = rel_dev(x, i, j, r0)[0]
        print(f"   {e:5s} residues 1-20: rms {np.sqrt((dv[free]**2).mean()):.2e} (n={free.sum()})   "
              f"others: rms {np.sqrt((dv[~free]**2).mean()):.2e}  max {dv[~free].max():.2e}")
