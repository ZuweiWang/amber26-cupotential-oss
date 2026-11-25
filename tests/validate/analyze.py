#!/usr/bin/env python3
"""Block-averaged stock vs cuPotential comparison for validate.sh output.

For every case dir: mean ± standard error (10 blocks, first 10 % discarded) of TEMP,
EPtot, Etot, Density; NVE Etot drift; and CV (cv.<mode>) mean/std.
z = (mode - stock) / sqrt(se_mode^2 + se_stock^2); |z| > 3 is flagged.
Usage: analyze.py <outdir>
"""
import math, re, sys, pathlib, statistics as st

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

def cv(path):
    out = []
    for line in pathlib.Path(path).read_text().splitlines():
        s = line.split()
        if not s or s[0].startswith("#"):
            continue
        out.append(float(s[1]))
    return out

def block(x, nb=10, skip=0.1):
    x = x[int(len(x) * skip):]
    n = len(x) // nb
    if n < 1:
        return float("nan"), float("nan"), float("nan")
    means = [st.mean(x[i * n:(i + 1) * n]) for i in range(nb)]
    return st.mean(x), st.stdev(means) / math.sqrt(nb), st.pstdev(x)

def drift_per_ns(recs):
    t = [r["TIME(PS)"] for r in recs]; e = [r["Etot"] for r in recs]
    tm, em = st.mean(t), st.mean(e)
    return 1000 * sum((a - tm) * (b - em) for a, b in zip(t, e)) / sum((a - tm) ** 2 for a in t)

def row(label, ref, val):
    (m0, e0, _), (m1, e1, _) = ref, val
    z = (m1 - m0) / math.hypot(e0, e1) if math.hypot(e0, e1) > 0 else float("nan")
    flag = "  <-- |z|>3" if abs(z) > 3 else ""
    return f"     {label:14s} {m1:12.4f} ± {e1:7.4f}   Δ {m1 - m0:+9.4f}   z {z:+6.2f}{flag}"

out = pathlib.Path(sys.argv[1])
for d in sorted(p for p in out.iterdir() if p.is_dir()):
    modes = sorted(f.suffix[1:] for f in d.glob("mdout.*"))
    if "stock" not in modes:
        continue
    modes = ["stock"] + [m for m in modes if m != "stock"]
    R = {m: records(d / f"mdout.{m}") for m in modes}
    print(f"== {d.name}   records: " + ", ".join(f"{m}={len(R[m])}" for m in modes))
    keys = ["TEMP(K)", "EPtot", "Etot"] if "nve" in d.name else ["TEMP(K)", "EPtot"]
    if "Density" in R["stock"][0]:
        keys.append("Density")
    for k in keys:
        ref = block([r[k] for r in R["stock"]])
        print(f"   {k:9s} stock {ref[0]:12.4f} ± {ref[1]:7.4f}  (fluct σ {ref[2]:.4f})")
        for m in modes[1:]:
            print(row(m, ref, block([r[k] for r in R[m]])))
    if "nve" in d.name:
        for m in modes:
            print(f"   Etot drift {m:13s} {drift_per_ns(R[m]):+9.2f} kcal/mol/ns   "
                  f"Etot σ {st.pstdev([r['Etot'] for r in R[m]]):.3f}")
    cvs = {m: d / f"cv.{m}" for m in modes if (d / f"cv.{m}").exists()}
    if "stock" in cvs:
        ref = block(cv(cvs["stock"]))
        print(f"   CV        stock {ref[0]:12.4f} ± {ref[1]:7.4f}  (σ {ref[2]:.4f}, n={len(cv(cvs['stock']))})")
        for m in modes[1:]:
            if m in cvs:
                v = block(cv(cvs[m]))
                print(row(m, ref, v) + f"   σ {v[2]:.4f}")
