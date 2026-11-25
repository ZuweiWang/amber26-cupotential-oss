#!/usr/bin/env python3
import numpy as np, pathlib, re, sys
F = pathlib.Path(sys.argv[1])
def rst(f):
    L = open(f).read().splitlines(); n = int(L[1].split()[0]); vals = []
    for l in L[2:]:
        vals += [float(l[i:i+12]) for i in range(0, len(l.rstrip()), 12)]
    a = np.array(vals[:6*n]).reshape(2*n, 3); return a[n:]
def tier(f):
    t = pathlib.Path(f).read_text()
    m = re.search(r"bonded=(\d), whole_step=(\d)", t); fb = "nb-only" if "bonded fallback" in t else ""
    return (f"bonded={m.group(1)} ws={m.group(2)} {fb}" if m else "NOT ACTIVE")
print(f"{'case':22s} {'max|Δv| stock':>14s} {'max|Δv_cupo-Δv_stock|':>22s} {'rel':>9s}  atoms>1e-3  tier(on/off)")
for c in sorted({p.name.rsplit('.', 1)[0] for p in F.iterdir()}):
    on, off = F / f"{c}.on", F / f"{c}.off"
    dv = {e: rst(on / f"rst.{e}") - rst(off / f"rst.{e}") for e in ("stock", "cupo")}
    ms = np.abs(dv["stock"]).max(); md = np.abs(dv["cupo"] - dv["stock"]).max()
    nat = int((np.linalg.norm(dv["stock"], axis=1) > 1e-3).sum())
    t1, t2 = tier(on / "so.cupo"), tier(off / "so.cupo")
    print(f"{c:22s} {ms:14.4e} {md:22.3e} {md/ms:9.1e}  {nat:10d}  {t1}{'' if t1 == t2 else ' / ' + t2}")
