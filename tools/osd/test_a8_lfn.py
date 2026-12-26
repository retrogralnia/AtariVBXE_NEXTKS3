"""Firmware test: VFAT long names in the file list, sorted list (directories first, names
case-insensitive), menu shows the start of the long name."""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from a8model import A8OSD
from sdmodel import make_fat32, SDCard

fails = 0
def check(cond, what):
    global fails
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond: fails += 1

def atr(n):
    return bytes([0x96, 0x02, n * 8, 0, 128, 0, 0]) + bytes(9) + bytes(n * 128)

def _cur_list_row(m):
    for r, l in enumerate(m.text().split('\n')):
        if r >= 2 and any(c.islower() for c in l): return r
    return 2

def _move_to(m, r):
    c = _cur_list_row(m)
    for _ in range(abs(r - c)): m.press('down' if r > c else 'up', 1, 1)

LONG = 'Long Name Game - The Very Long Title (1985).atr'
img = make_fat32({'ZEBRA.ATR': atr(3), 'LONGNA~1.ATR|' + LONG: atr(4), 'APPLE.ATR': atr(5),
                  'POLSKI~1.ATR|Żółw.atr': atr(6), 'SUBDIR/X.ATR': atr(7),
                  'AAA.CAR': bytes(8208)},
                 subdir='ATARI', total_mb=64, fragment=True)
m = A8OSD(SDCard(img))
m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=600)
m.press('f12')
m.frames(10)
m.press('enter', 2, 3)
m.run_until(lambda: '<EJECT>' in m.text().upper(), limit_frames=3000)
m.frames(10)
rows = [l.strip().upper() for l in m.text().split('\n')[2:15] if l.strip()]
print('\n'.join(rows))
files = [r for r in rows if r.endswith('.ATR')]
check(rows[0] == '<EJECT>', 'entry 0 stays first')
check('SUBDIR/' in rows and rows.index('SUBDIR/') < rows.index(files[0]), 'directories before files')
exp = ['???W.ATR', 'APPLE.ATR', 'ZEBRA.ATR']
check([r for r in rows if r in exp] == exp, 'files sorted by name, non-ASCII characters as ?')
lrow = [r for r in rows if r.startswith('LONG NAME')]
check(lrow == [LONG.upper()[:30]], 'long name shown (30 characters)')
check(rows.index(lrow[0]) == rows.index('APPLE.ATR') + 1, 'long name sorted between APPLE and ZEBRA')
check('AAA.CAR' not in rows, 'extension filter still on the 8.3 name')

# pick the long-named file: drive loaded, menu shows the start of the long name
t = m.text().split('\n')
r = [i for i, l in enumerate(t) if l.strip().upper().startswith('LONG NAME')][0]
_move_to(m, r)
m.press('enter', 2, 2)
m.run_until(lambda: 'SCANLINES' in m.text().upper(), limit_frames=3000)
m.frames(5)
check(m.sram[0x300000:0x300000 + 16 + 4 * 128] == atr(4), 'long-named ATR loaded into D1')
check('LONG NAM' in m.text().split('\n')[2].upper(), 'menu D1: start of the long name')

# sub directory: '..' back
m.press('enter', 2, 3)
m.run_until(lambda: '<EJECT>' in m.text().upper(), limit_frames=3000)
m.frames(10)
t = m.text().split('\n')
r = [i for i, l in enumerate(t) if l.strip().upper() == 'SUBDIR/'][0]
_move_to(m, r)
m.press('enter', 2, 2)
m.run_until(lambda: 'X.ATR' in m.text().upper(), limit_frames=3000)
m.frames(10)
check('X.ATR' in m.text().upper() and 'ZEBRA' not in m.text().upper(), 'sub directory listed')

print('TEST_A8_LFN:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
