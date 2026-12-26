#!/usr/bin/env python3
"""Convert Altera .mif files to plain .mem files (one binary word per line,
address order) that rtl/components/bram.vhd reads with std.textio at
elaboration time (Vivado and GHDL both support this).
Usage: python tools/mif2mem.py file.mif [...]   -> writes file.mem next to it
"""
import re, sys, pathlib

def convert(src: pathlib.Path) -> pathlib.Path:
    txt = src.read_text()
    depth = int(re.search(r"DEPTH\s*=\s*(\d+)", txt).group(1))
    width = int(re.search(r"WIDTH\s*=\s*(\d+)", txt).group(1))
    arad = re.search(r"ADDRESS_RADIX\s*=\s*(\w+)", txt).group(1).upper()
    drad = re.search(r"DATA_RADIX\s*=\s*(\w+)", txt).group(1).upper()
    base = {"HEX": 16, "BIN": 2, "DEC": 10, "UNS": 10, "OCT": 8}
    body = txt.split("BEGIN", 1)[1].split("END", 1)[0]
    words = [0] * depth
    for m in re.finditer(r"([0-9A-Fa-f\[\]\.]+)\s*:\s*([0-9A-Fa-f ]+);", body):
        a, d = m.group(1), m.group(2).split()
        if a.startswith("["):
            lo, hi = a.strip("[]").split("..")
            rng = range(int(lo, base[arad]), int(hi, base[arad]) + 1)
        else:
            rng = range(int(a, base[arad]), int(a, base[arad]) + len(d))
        for i, addr in enumerate(rng):
            words[addr] = int(d[i % len(d)], base[drad])
    dst = src.with_suffix(".mem")
    dst.write_text("".join(format(w, f"0{width}b") + "\n" for w in words))
    return dst

if __name__ == "__main__":
    for f in sys.argv[1:]:
        print("written", convert(pathlib.Path(f)))
