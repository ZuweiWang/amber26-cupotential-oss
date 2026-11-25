#!/usr/bin/env python3
"""Minimal prmtop reader: atom names, residues, H-bond list with equilibrium lengths."""
import sys
def read(path):
    sec, fmt, data = None, None, {}
    for line in open(path):
        if line.startswith("%FLAG"):
            sec = line.split()[1]; data[sec] = []
        elif line.startswith("%FORMAT"):
            f = line[line.index("(")+1:line.index(")")]
            n, w = (f.split("a") if "a" in f else f.split("I") if "I" in f else f.split("E"))
            fmt = (f[len(n)], int(w.split(".")[0]))
        elif sec and not line.startswith("%"):
            s = line.rstrip("\n"); w = fmt[1]
            for i in range(0, len(s), w):
                tok = s[i:i+w]
                if not tok.strip(): continue
                data[sec].append(tok.strip() if fmt[0] == "a" else int(tok) if fmt[0] == "I" else float(tok))
    return data
def atoms(d):
    rp = d["RESIDUE_POINTER"] + [len(d["ATOM_NAME"]) + 1]
    out = []
    for r, lab in enumerate(d["RESIDUE_LABEL"]):
        for a in range(rp[r], rp[r+1]):
            out.append((a, r + 1, lab, d["ATOM_NAME"][a-1]))
    return out
if __name__ == "__main__":
    d = read(sys.argv[1]); A = atoms(d)
    want = {(int(r), n) for r, n in (x.split(":") for x in sys.argv[2:])}
    for a, r, lab, n in A:
        if (r, n) in want: print(a, r, lab, n)
