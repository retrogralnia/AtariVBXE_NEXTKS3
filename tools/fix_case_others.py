#!/usr/bin/env python3
"""NEXT: add 'when others' branches to case statements that GHDL/Vivado reject
("missing choice(s)"). Usage: fix_case_others.py file:line [file:line ...]
line = line of the first 'when' of the case (as reported by GHDL)."""
import re, sys
from collections import defaultdict

CASE_RE = re.compile(r'^\s*case\b.*\bis\b', re.I)
END_RE = re.compile(r'^\s*end\s+case\b', re.I)
WHEN_RE = re.compile(r'^\s*when\b(.*?)=>(.*)$', re.I)

def fix(path, lines_no):
    lines = open(path, encoding='latin-1').read().split('\n')
    inserts = []
    for ln in lines_no:
        i = ln - 1
        while not CASE_RE.match(lines[i]):
            i -= 1
        depth, j = 0, i
        while True:
            if CASE_RE.match(lines[j]) and not re.match(r'^\s*end\b', lines[j], re.I):
                depth += 1
            elif END_RE.match(lines[j]):
                depth -= 1
                if depth == 0:
                    break
            j += 1
        # body of the first branch
        m = WHEN_RE.match(lines[ln - 1])
        first = m.group(2).strip() if m else ''
        if first.lower().startswith('return'):
            stmt = first if first.endswith(';') else first + ';'
        else:
            k = ln
            while not lines[k].strip():
                k += 1
            nxt = lines[k].strip()
            stmt = nxt if nxt.lower().startswith('return') else 'null;'
        indent = re.match(r'^(\s*)', lines[ln - 1]).group(1)
        inserts.append((j, f'{indent}when others => {stmt} -- NEXT: added for Vivado/GHDL'))
    for j, txt in sorted(inserts, reverse=True):
        lines.insert(j, txt)
    open(path, 'w', encoding='latin-1', newline='').write('\n'.join(lines))

if __name__ == '__main__':
    by = defaultdict(list)
    for a in sys.argv[1:]:
        f, l = a.rsplit(':', 1)
        by[f].append(int(l))
    for f, ls in by.items():
        fix(f, ls)
        print('fixed', f, ls)
