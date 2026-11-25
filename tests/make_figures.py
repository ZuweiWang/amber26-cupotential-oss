#!/usr/bin/env python3
"""Build all figures + results.json from the outputs of the test suites in $CUPO_TEST_OUT.

Run after bench/run_benchmarks.sh, validate/validate.sh + validate/seeds.sh and nmrc/run_all.sh:
    CUPO_TEST_OUT=/path/to/cupo_test_out python3 tests/make_figures.py
Figures go to $CUPO_TEST_OUT/figures.
NOTE: data obtained with the early-access cuPotential runtime may not be published without
NVIDIA's permission (cuPotential SLA section 2.12).
"""
import json, math, os, re, pathlib, statistics as st
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = pathlib.Path(os.environ.get("CUPO_TEST_OUT", "cupo_test_out")).resolve()
T26 = ROOT
FIG = ROOT / "figures"
FIG.mkdir(parents=True, exist_ok=True)

# ---- palette (validated with the dataviz validator; light surface) ----
SURF, INK, INK2, MUTED, GRID, AXIS = "#fcfcfb", "#0b0b0b", "#52514e", "#898781", "#e1e0d9", "#c3c2b7"
C = {"stock": "#2a78d6", "prolate": "#eb6834", "ewald": "#1baf7a"}      # fixed entity colours
RAMP = ["#86b6ef", "#3987e5", "#1c5cab", "#0d366b"]                     # ordinal blue (levels)

plt.rcParams.update({
    "figure.facecolor": SURF, "axes.facecolor": SURF, "savefig.facecolor": SURF,
    "axes.edgecolor": AXIS, "axes.labelcolor": INK2, "xtick.color": MUTED, "ytick.color": MUTED,
    "text.color": INK, "axes.titlecolor": INK, "axes.titlesize": 11, "axes.titleweight": "bold",
    "axes.labelsize": 9.5, "xtick.labelsize": 9, "ytick.labelsize": 9, "legend.fontsize": 9,
    "legend.frameon": False, "axes.spines.top": False, "axes.spines.right": False,
    "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.6, "axes.axisbelow": True,
    "font.family": "DejaVu Sans", "figure.dpi": 150,
})
R = {}  # numbers exported to results.json


def save(fig, name):
    fig.savefig(FIG / name, bbox_inches="tight", dpi=150)
    plt.close(fig)


# ---------------- helpers ----------------
def records(mdout):
    txt = pathlib.Path(mdout).read_text(errors="replace").split("A V E R A G E S")[0]
    out = []
    for blk in re.split(r"\n(?= NSTEP =)", txt)[1:]:
        d = {}
        for k, v in re.findall(r"([A-Za-z][A-Za-z0-9 \-()]*?)\s*=\s*(-?\d+\.\d+|-?\d+)", blk[:1200]):
            d.setdefault(k.strip(), float(v))
        if "NSTEP" in d and "TEMP(K)" in d:
            out.append(d)
    return out


def block(x, nb=10, skip=0.1):
    x = list(x)[int(len(x) * skip):]
    n = len(x) // nb
    m = [st.mean(x[i * n:(i + 1) * n]) for i in range(nb)]
    return st.mean(x), st.stdev(m) / math.sqrt(nb)


def seeds_stat(vals):
    return st.mean(vals), st.stdev(vals) / math.sqrt(len(vals))


def z(a, b):
    return (b[0] - a[0]) / math.hypot(a[1], b[1])


def cvcol(path, col=1, torsion=False):
    v = np.loadtxt(path, comments="#")
    v = v[:, col] if v.ndim > 1 else v
    if torsion:
        v = np.where(v < -30, v + 360, v)
    return v[len(v) // 10:]


def drift(recs):
    t = np.array([r["TIME(PS)"] for r in recs]); e = np.array([r["Etot"] for r in recs])
    return 1000 * np.polyfit(t, e, 1)[0]


# =============== 1. throughput (standard protocols) ===============
PROTO = [("nvt_langevin_2fs", "NVT Langevin"), ("nvt_middle_2fs", "NVT middle scheme"), ("npt_mc100_2fs", "NPT MC barostat")]
SYS = [("jac", "JAC / DHFR · 23,558 atoms"), ("fix", "Factor IX · 90,906 atoms")]
bench = {s: json.loads((T26 / "bench" / f"{s}.json").read_text()) for s, _ in SYS}
R["throughput"] = {s: {p: {m: bench[s][p][m]["last_ns_day"] for m in bench[s][p]} for p, _ in PROTO} for s, _ in SYS}

fig, axes = plt.subplots(1, 2, figsize=(11, 4.2), sharey=False)
w = 0.26
for ax, (s, title) in zip(axes, SYS):
    x = np.arange(len(PROTO))
    for k, (m, lab, col) in enumerate([("stock", "Stock Amber26", C["stock"]),
                                       ("phase2_prolate", "cuPotential · prolate", C["prolate"]),
                                       ("phase2_ewald", "cuPotential · ewald", C["ewald"])]):
        vals = [bench[s][p][m]["last_ns_day"] for p, _ in PROTO]
        ax.bar(x + (k - 1) * w, vals, width=w - 0.03, color=col, label=lab, edgecolor=SURF, linewidth=1.5)
        if m != "stock":
            for xi, v, p in zip(x, vals, PROTO):
                sp = v / bench[s][p[0]]["stock"]["last_ns_day"]
                ax.text(xi + (k - 1) * w, v + 40, f"{sp:.1f}×", ha="center", va="bottom", fontsize=8.5, color=INK2)
    ax.set_xticks(x, [p[1] for p in PROTO]); ax.set_title(title, loc="left")
    ax.set_ylabel("ns/day (higher is better)"); ax.grid(axis="x", visible=False)
    ax.set_ylim(0, max(bench[s][p]["phase2_prolate"]["last_ns_day"] for p, _ in PROTO) * 1.15)
axes[0].legend(loc="upper right", ncol=1)
fig.suptitle("Throughput, 50,000 steps (100 ps), 2 fs, 8 Å cutoff — labels are speedup vs stock",
             x=0.01, ha="left", fontsize=10, color=INK2)
fig.tight_layout()
save(fig, "fig1_throughput.png")

# =============== 2. speedup by acceleration level ===============
LEV = [("phase1_nb", "+ nonbonded"), ("stage2a_bonded", "+ bonded"), ("phase2_prolate", "+ whole-step batching")]
fig, axes = plt.subplots(1, 2, figsize=(11, 3.8), sharey=True)
for ax, (s, title) in zip(axes, SYS):
    x = np.arange(len(PROTO))
    for k, (m, lab) in enumerate(LEV):
        vals = [bench[s][p][m]["last_ns_day"] / bench[s][p]["stock"]["last_ns_day"] for p, _ in PROTO]
        ax.bar(x + (k - 1) * w, vals, width=w - 0.03, color=RAMP[k + 1], label=lab, edgecolor=SURF, linewidth=1.5)
        if k == 2:
            for xi, v in zip(x, vals):
                ax.text(xi + (k - 1) * w, v + 0.05, f"{v:.2f}×", ha="center", va="bottom", fontsize=8.5, color=INK2)
    ax.axhline(1, color=INK2, lw=1, ls=(0, (3, 3)))
    ax.set_ylim(0, 4.3)
    ax.set_xticks(x, [p[1] for p in PROTO]); ax.set_title(title, loc="left"); ax.grid(axis="x", visible=False)
axes[0].set_ylabel("speedup vs stock (×)")
h, l = axes[0].get_legend_handles_labels()
fig.legend(h, l, loc="lower center", ncol=3, bbox_to_anchor=(0.5, -0.04))
fig.suptitle("Where the speedup comes from — each level adds one more part of the MD step to cuPotential (prolate); dashed line = stock (1×)",
             x=0.01, ha="left", fontsize=10, color=INK2)
fig.tight_layout(rect=(0, 0.06, 1, 1))
save(fig, "fig2_levels.png")

# =============== 3. enhanced sampling ===============
ex = {}
for line in (T26 / "bench" / "extra.log").read_text().splitlines()[1:]:
    p = line.split()
    ex[p[0]] = dict(stock_bin=float(p[1]), cupo_off=float(p[2]), cupo_on=float(p[3]),
                    mode=" ".join(p[5:]))
R["enhanced"] = ex
lab = {"jac_langevin": "JAC plain Langevin (reference)", "jac_nmr": "JAC + NMR umbrella (nmropt)",
       "nfe_pmd": "NFE umbrella (3,143 atoms)", "jac_plumed": "JAC + PLUMED restraint"}
path = {"jac_langevin": "full: nonbonded + bonded + batching", "jac_nmr": "nonbonded only, no batching",
        "nfe_pmd": "nonbonded + bonded, no batching", "jac_plumed": "nonbonded + bonded, no batching"}
order = ["jac_langevin", "jac_nmr", "nfe_pmd", "jac_plumed"]
fig, ax = plt.subplots(figsize=(9, 3.4))
y = np.arange(len(order))[::-1]
sp = [ex[c]["cupo_on"] / ex[c]["stock_bin"] for c in order]
ax.barh(y, sp, height=0.55, color=C["prolate"], edgecolor=SURF)
for yi, v, c in zip(y, sp, order):
    ax.text(v + 0.05, yi, f"{v:.2f}×   ({ex[c]['stock_bin']:.0f} → {ex[c]['cupo_on']:.0f} ns/day)",
            va="center", fontsize=8.5, color=INK2)
    ax.text(0.04, yi - 0.38, path[c], va="center", fontsize=7.5, color=MUTED)
ax.axvline(1, color=AXIS, lw=1)
ax.set_yticks(y, [lab[c] for c in order]); ax.set_xlim(0, 5); ax.set_ylim(-0.75, len(order) - 0.45)
ax.grid(axis="y", visible=False)
ax.set_xlabel("speedup vs stock Amber26 binary (×)")
ax.set_title("Enhanced sampling: speedup with cuPotential (prolate), 100 ps runs", loc="left")
fig.tight_layout()
save(fig, "fig3_enhanced.png")

# =============== 4. validation z-scores ===============
V = T26 / "validate" / "out"; N = T26 / "nmrc" / "stats"
rows = []   # (label, mode, z)


def add_block(label, d, key, modes, stockname="stock", altname=None):
    rs = records(d / f"mdout.{stockname}")
    a = block([r[key] for r in rs])
    for m, tag in modes:
        rm = records(d / f"mdout.{m}")
        rows.append((label, tag, z(a, block([r[key] for r in rm]))))


add_block("JAC NVE · temperature", V / "jac_nve", "TEMP(K)", [("full_prolate", "prolate"), ("full_ewald", "ewald")])
add_block("JAC NVT · temperature", V / "jac_nvt", "TEMP(K)", [("full_prolate", "prolate"), ("full_ewald", "ewald")])
add_block("JAC NVT · potential energy", V / "jac_nvt", "EPtot", [("full_prolate", "prolate"), ("full_ewald", "ewald")])
add_block("JAC NPT · density", V / "jac_npt", "Density", [("full_prolate", "prolate"), ("full_ewald", "ewald"), ("nb_prolate", "nb")])
add_block("Factor IX NPT · density", V / "fix_npt", "Density", [("full_prolate", "prolate"), ("full_ewald", "ewald")])
add_block("Factor IX NPT · potential energy", V / "fix_npt", "EPtot", [("full_prolate", "prolate"), ("full_ewald", "ewald")])
add_block("Octahedral NVT · temperature", N / "oct_nvt", "TEMP(K)", [("cupo", "prolate")])
add_block("Octahedral NVT · potential energy", N / "oct_nvt", "EPtot", [("cupo", "prolate")])
add_block("Octahedral NPT · density", N / "oct_npt", "Density", [("cupo", "prolate")])
add_block("JAC no-SHAKE NVE · temperature", N / "jac_ntc1_nve", "TEMP(K)", [("cupo", "prolate")])
add_block("JAC noshakemask NVE · temperature", N / "jac_noshake_nve", "TEMP(K)", [("cupo", "prolate")])

# single-run CV distributions (fast CVs)
for lab_, d, mode_file in (("PLUMED restraint distance", V / "jac_plumed", "full_prolate"),
                           ("NFE collective variable", V / "nfe_pmd", "full_prolate")):
    a = block(list(cvcol(d / "cv.stock"))); b = block(list(cvcol(d / f"cv.{mode_file}")))
    rows.append((lab_, "prolate", z(a, b)))

# seed-based comparisons
nmr_s = [cvcol(T26 / "validate/out/jac_nmr/cv.stock").mean()] + \
        [cvcol(p / "cv.stock").mean() for p in sorted((T26 / "validate/seeds").glob("s*"))]
nmr_c = [cvcol(T26 / "validate/out/jac_nmr/cv.full_prolate").mean()] + \
        [cvcol(p / "cv.full_prolate").mean() for p in sorted((T26 / "validate/seeds").glob("s*"))]
R["nmr_seeds"] = {"stock": nmr_s, "cupo": nmr_c}
rows.append(("JAC NMR umbrella distance (5 seeds)", "prolate", z(seeds_stat(nmr_s), seeds_stat(nmr_c))))

umb = sorted(N.glob("oct_umb_*"))
U = {}
for col, name, tor in ((1, "distance", False), (2, "angle", False), (3, "torsion", True)):
    U[name] = {e: [cvcol(d / f"cv.{e}", col, tor).mean() for d in umb] for e in ("stock", "cupo")}
    rows.append((f"Octahedral umbrella {name} (6 seeds)", "prolate",
                 z(seeds_stat(U[name]["stock"]), seeds_stat(U[name]["cupo"]))))
R["umbrella_seeds"] = U


def restr_mean(f):
    v = [float(x) for x in re.findall(r"RESTRAINT  =\s*(-?[\d.]+)", pathlib.Path(f).read_text().split("A V E R A G E S")[0])]
    return st.mean(v[len(v) // 10:])


ntr = {e: [restr_mean(N / d / f"mdout.{e}") for d in ("oct_ntr_npt", "oct_ntr_npt_s104", "oct_ntr_npt_s105")] for e in ("stock", "cupo")}
R["ntr_seeds"] = ntr
rows.append(("Positional-restraint energy (3 seeds)", "prolate", z(seeds_stat(ntr["stock"]), seeds_stat(ntr["cupo"]))))
R["zscores"] = rows

labels = list(dict.fromkeys(r[0] for r in rows))
fig, ax = plt.subplots(figsize=(9, 0.33 * len(labels) + 1.4))
ypos = {l: len(labels) - 1 - i for i, l in enumerate(labels)}
ax.axvspan(-2, 2, color="#f0efec", zorder=0)
for xv in (-3, 3):
    ax.axvline(xv, color=MUTED, lw=1, ls=(0, (3, 3)))
ax.axvline(0, color=AXIS, lw=1)
off = {"prolate": 0.0, "ewald": 0.18, "nb": -0.18}
mk = {"prolate": dict(color=C["prolate"], marker="o", s=42),
      "ewald": dict(color=C["ewald"], marker="D", s=36),
      "nb": dict(facecolor=SURF, edgecolor=C["prolate"], marker="o", s=42, linewidths=1.6)}
names = {"prolate": "cuPotential · prolate (full mode)", "ewald": "cuPotential · ewald (full mode)",
         "nb": "cuPotential · prolate, nonbonded only"}
seen = set()
for l, m, zv in rows:
    kw = dict(mk[m]); kw["label"] = names[m] if m not in seen else None; seen.add(m)
    ax.scatter(np.clip(zv, -4.4, 4.4), ypos[l] + off[m], zorder=3, **kw)
ax.set_yticks(list(ypos.values()), list(ypos.keys())); ax.set_xlim(-4.5, 4.5)
ax.set_xlabel("z = (cuPotential − stock) / combined standard error"); ax.grid(axis="y", visible=False)
ax.text(2.05, len(labels) - 0.4, "|z| < 2", fontsize=8, color=MUTED); ax.text(3.05, len(labels) - 0.4, "|z| = 3", fontsize=8, color=MUTED)
ax.set_title("Statistical agreement with stock Amber26 (block or seed error bars)", loc="left")
ax.legend(loc="upper center", bbox_to_anchor=(0.5, -0.1 - 0.4 / len(labels)), ncol=3)
fig.tight_layout()
save(fig, "fig4_validation_z.png")

# =============== 5. NVE energy conservation ===============
fig, ax = plt.subplots(figsize=(9, 3.6))
R["nve_drift"] = {}
for m, lab_, col in (("stock", "Stock Amber26", C["stock"]), ("full_prolate", "cuPotential · prolate", C["prolate"]),
                     ("full_ewald", "cuPotential · ewald", C["ewald"])):
    rs = records(V / "jac_nve" / f"mdout.{m}")
    t = np.array([r["TIME(PS)"] for r in rs]); e = np.array([r["Etot"] for r in rs])
    R["nve_drift"][m] = drift(rs)
    nb = len(t) // 10                                   # 10 records = 2 ps blocks
    tb = t[:nb * 10].reshape(nb, 10).mean(1) - t[0]
    eb = e[:nb * 10].reshape(nb, 10).mean(1)
    ax.plot(tb, eb - eb[:3].mean(), color=col, lw=2, label=f"{lab_}  (drift {drift(rs):+.1f} kcal/mol/ns)")
ax.axhline(0, color=AXIS, lw=1)
ax.set_xlabel("time (ps)"); ax.set_ylabel("Etot − initial (kcal/mol)\n2 ps block means")
ax.set_title("JAC NVE energy conservation, 200 ps, 2 fs, SHAKE tol 1e-6, 9 Å cutoff", loc="left", pad=34)
ax.legend(loc="lower left", bbox_to_anchor=(0, 1.0), ncol=3, fontsize=8.5)
fig.tight_layout()
save(fig, "fig5_nve_energy.png")

# =============== 6. umbrella seed comparison ===============
panels = [("JAC NMR distance (Å)", R["nmr_seeds"]["stock"], R["nmr_seeds"]["cupo"]),
          ("Octahedral distance (Å)", U["distance"]["stock"], U["distance"]["cupo"]),
          ("Octahedral angle (°)", U["angle"]["stock"], U["angle"]["cupo"]),
          ("Octahedral torsion ψ11 (°)", U["torsion"]["stock"], U["torsion"]["cupo"])]
fig, axes = plt.subplots(1, 4, figsize=(12, 3.4))
for ax, (title, s, c) in zip(axes, panels):
    for xi, vals, col, lab_ in ((0, s, C["stock"], "Stock"), (1, c, C["prolate"], "cuPotential")):
        jit = np.linspace(-0.12, 0.12, len(vals))
        ax.scatter(xi + jit, vals, color=col, s=34, zorder=3, edgecolor=SURF, linewidth=1)
        m, se = seeds_stat(vals)
        ax.errorbar(xi + 0.28, m, yerr=se, fmt="_", color=INK2, ms=14, capsize=0, lw=1.6, zorder=4)
    ax.set_xticks([0, 1], ["Stock", "cuPotential"]); ax.set_xlim(-0.5, 1.6); ax.grid(axis="x", visible=False)
    zz = z(seeds_stat(s), seeds_stat(c))
    ax.set_title(f"{title}\nz = {zz:+.2f}  ({len(s)} seeds each)", loc="left", fontsize=10)
fig.suptitle("Umbrella sampling: per-seed means (dots) and mean ± standard error over seeds (bars)",
             x=0.01, ha="left", fontsize=10, color=INK2)
fig.tight_layout()
save(fig, "fig6_umbrella_seeds.png")

# =============== 7. restraint force tests ===============
ft = {}
for line in (T26 / "nmrc" / "force_results.txt").read_text().splitlines()[1:]:
    p = line.split()
    case, kind = p[0].rsplit(".", 1)
    ft.setdefault(case, {})[kind] = (float(p[1]), float(p[2]))     # (signal, mismatch)
R["force_tests"] = ft
pretty = {"dist": "distance", "angle": "angle", "torsion": "torsion", "comdist": "COM distance",
          "comangle": "COM angle", "r6av": "r⁻⁶-averaged distance", "combined": "distance + angle + torsion",
          "restramp": "time-ramped weight (&wt REST)", "jar": "steered MD (jar=1)"}
rows7 = [(pretty[o], ft[o]["ntpr4"]) for o in pretty] + \
        [("positional (ntr=1), 4 steps", ft["ntr"]["ntpr4"]), ("positional (ntr=1), 1 step", ft["ntr"]["step1"])]
fig, ax = plt.subplots(figsize=(9, 4.4))
yy = np.arange(len(rows7))[::-1]
ax.axvspan(3e-8, 1.5e-7, color="#f0efec", zorder=0)
ax.text(1.6e-7, yy[0] + 0.45, "restart-file precision", fontsize=8, color=MUTED, va="center")
for (name, (sig, mis)), y_ in zip(rows7, yy):
    ax.plot([mis, sig], [y_, y_], color=AXIS, lw=1.2, zorder=1)
ax.scatter([s for _, (s, _) in rows7], yy, color=C["stock"], s=40, zorder=3, label="restraint impulse, stock (signal)")
ax.scatter([m for _, (_, m) in rows7], yy, color=C["prolate"], marker="D", s=36, zorder=3,
           label="cuPotential − stock difference")
ax.set_xscale("log"); ax.set_xlim(3e-8, 1)
ax.set_yticks(yy, [r[0] for r in rows7]); ax.set_ylim(-0.6, len(rows7) - 0.1); ax.grid(axis="y", visible=False)
ax.set_xlabel("max velocity change on any atom (Å/ps, log scale)")
ax.set_title("Exact restraint-force tests (octahedral protein): restraint on − off, energy-free steps", loc="left", pad=28)
ax.legend(loc="lower left", bbox_to_anchor=(0, 1.0), ncol=2, fontsize=8.5)
fig.tight_layout()
save(fig, "fig7_force_tests.png")

# ---------- extras for the tables ----------
def summarize(d, key, modes):
    a = block([r[key] for r in records(d / "mdout.stock")])
    out = {"stock": a}
    for m in modes:
        out[m] = block([r[key] for r in records(d / f"mdout.{m}")])
    return out


R["density"] = {"jac": summarize(V / "jac_npt", "Density", ["nb_prolate", "full_prolate", "full_ewald"]),
                "fix": summarize(V / "fix_npt", "Density", ["full_prolate", "full_ewald"]),
                "oct": summarize(N / "oct_npt", "Density", ["cupo"])}
(ROOT / "results.json").write_text(json.dumps(R, indent=1, default=float))
print("figures:", sorted(p.name for p in FIG.glob("*.png")))
print(json.dumps({"density": R["density"], "nve_drift": R["nve_drift"]}, indent=1, default=float))
for l, m, zv in rows:
    print(f"{zv:+6.2f}  {m:8s} {l}")
