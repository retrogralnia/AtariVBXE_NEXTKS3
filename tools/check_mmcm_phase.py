"""Checks the output phases of all MMCME2 instances in rtl/: the hardware can only do multiples of
45 / CLKOUTn_DIVIDE degrees, Vivado rounds other values.

Usage: python check_mmcm_phase.py [directory]       exit code 1 if a phase is wrong or no MMCM is found

SPDX-License-Identifier: GPL-3.0-or-later
"""
import os
import re
import sys

INSTANCE = re.compile(r'\bMMCME2_(?:BASE|ADV)\b\s*generic\s+map\s*\(', re.I)
NUMBER = re.compile(r'[+-]?\d[\d_]*(?:\.\d+)?')


def generics(text, start):
    """Generic map whose '(' ends at `start`: {NAME: value text}."""
    depth, end = 1, start
    while depth and end < len(text):
        depth += {'(': 1, ')': -1}.get(text[end], 0)
        end += 1
    items = (item.partition('=>') for item in text[start:end - 1].split(','))
    return {name.strip().upper(): value.strip() for name, arrow, value in items if arrow}


def number(text):
    if not NUMBER.fullmatch(text):
        raise ValueError(f'"{text}" is not a number')
    return float(text.replace('_', ''))


def check_text(text):
    """Yields (output, divide, phase, good) for all outputs in a VHDL source with a phase."""
    text = re.sub(r'--[^\n]*', '', text)
    for m in INSTANCE.finditer(text):
        values = generics(text, m.end())
        for n in range(7):
            phase = values.get(f'CLKOUT{n}_PHASE')
            if phase is None:
                continue
            divide = values.get(f'CLKOUT{n}_DIVIDE_F', values.get(f'CLKOUT{n}_DIVIDE', '1'))
            phase, divide = number(phase), number(divide)
            steps = phase * divide / 45
            yield f'CLKOUT{n}', divide, phase, abs(steps - round(steps)) < 1e-6
        yield None, 0, 0, True              # one instance seen


def main(args):
    root = args[0] if args else os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'rtl')
    instances, wrong = 0, 0
    for folder, _, names in os.walk(root):
        for name in sorted(names):
            if not name.lower().endswith(('.vhd', '.vhdl')):
                continue
            path = os.path.join(folder, name)
            with open(path, encoding='latin-1') as f:
                text = f.read()
            try:
                for output, divide, phase, good in check_text(text):
                    if output is None:
                        instances += 1
                        continue
                    wrong += not good
                    print(f'{"ok   " if good else "WRONG"} {os.path.normpath(path)}: {output} divide {divide:g}, '
                          f'phase {phase:g} (step {45 / divide:g})')
            except ValueError as e:
                wrong += 1
                print(f'WRONG {os.path.normpath(path)}: {e}')
    if not instances and not wrong:
        print(f'no MMCME2 with a generic map found in {os.path.normpath(root)}')
        return 1
    return 1 if wrong else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
