#!/usr/bin/env python3
"""Statistical stock-vs-cuPotential comparison for run_fallback_tests.sh output dirs.

For each test: mean/std of TEMP, Etot, EPtot (and Density when NPT) over the per-ntpr
records (averages/RMS blocks excluded), the NVE Etot drift, and mean/std of the
auxiliary CV files (dist.dat, COLVAR, pmd.txt).  VDWAALS/EELEC are NOT compared:
cuPotential reports combined direct-space energy in EELEC (by design upstream).
Usage: compare_stats.py <outdir>
"""
import re, sys, pathlib, statistics as st

def records(mdout):
    txt = pathlib.Path(mdout).read_text()
    txt = txt.split("A V E R A G E S")[0]
    recs = []
    for blk in re.split(r"\n(?= NSTEP =)", txt)[1:]:
        d = {}
        for k, v in re.findall(r"([A-Za-z][A-Za-z0-9 \-()]*?)\s*=\s*(-?\d+\.\d+|-?\d+)", blk[:1200]):
            d.setdefault(k.strip(), float(v))
        if "NSTEP" in d:
            recs.append(d)
    return recs

def cv(path):
    vals = []
    for line in pathlib.Path(path).read_text().splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        vals.append(float(line.split()[1]))
    return vals

def ms(x):
    return (st.mean(x), st.pstdev(x)) if x else (float("nan"), float("nan"))

def drift(recs):
    # kcal/mol per ps from linear fit of Etot vs TIME(PS)
    t = [r["TIME(PS)"] for r in recs]; e = [r["Etot"] for r in recs]
    if len(t) < 2: return float("nan")
    tm, em = st.mean(t), st.mean(e)
    return sum((a - tm) * (b - em) for a, b in zip(t, e)) / sum((a - tm) ** 2 for a in t)

out = pathlib.Path(sys.argv[1])
for d in sorted(p for p in out.iterdir() if p.is_dir()):
    s, p = d / "mdout.stock", d / "mdout.patched"
    if not (s.exists() and p.exists()):
        continue
    rs, rp = records(s), records(p)
    print(f"== {d.name}  (records: stock {len(rs)}, cupo {len(rp)})")
    keys = ["TEMP(K)", "Etot", "EPtot"] + (["Density"] if "Density" in rs[0] else [])
    for k in keys:
        (a, sa), (b, sb) = ms([r[k] for r in rs]), ms([r[k] for r in rp])
        print(f"   {k:9s} stock {a:12.3f} ± {sa:8.3f}   cupo {b:12.3f} ± {sb:8.3f}   diff {b - a:+9.3f}")
    if "nve" in d.name:
        print(f"   Etot drift (kcal/mol/ps): stock {drift(rs):+.3f}   cupo {drift(rp):+.3f}")
    for f in ("dist", "COLVAR", "pmd"):
        fs, fp = d / f"{f}.stock", d / f"{f}.patched"
        if fs.exists() and fp.exists():
            (a, sa), (b, sb) = ms(cv(fs)), ms(cv(fp))
            print(f"   {f:9s} stock {a:12.4f} ± {sa:8.4f}   cupo {b:12.4f} ± {sb:8.4f}   diff {b - a:+9.4f}")
