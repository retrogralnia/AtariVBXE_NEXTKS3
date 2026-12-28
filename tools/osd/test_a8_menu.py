"""Firmware test: section headings of the menu. Every item can be reached in both directions, the cursor skips
the headings, and the heading above the first item of a section stays visible."""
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

SECTIONS = (('START', 'COLD START,D1:,D2:,D3:,D4:,CARTRIDGE,CASSETTE,SD CARD'), ('DISK DRIVE', 'DISK SPEED,DISK SOUND'),
            ('GAMEPADS', 'PAD MODE,DISABLE UP,SWAP JOYS'), ('COMPUTER', 'MACHINE,OS,BASIC,MEMORY,CPU SPEED,VBXE,POKEY'),
            ('PICTURE', 'SCANLINES,VIDEO OUT'), ('EXIT', 'EXIT TO NEXT'))
LINES, ITEMS = [], []
for name, items in SECTIONS:
    LINES.append('-' + name)
    for i in items.split(','): LINES.append(i); ITEMS.append(i)

m = A8OSD(SDCard(make_fat32({'GAME.ATR': bytes(400)}, subdir='ATARI', total_mb=64)))
m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=600)
m.press('f12', 3, 10)

def look(expected):
    text = m.text().split('\n')[1:16]
    marked = [n for n, l in enumerate(text) if any(c.islower() for c in l)]
    if len(marked) != 1 or not text[marked[0]].upper().startswith(' ' + expected): return f'cursor not on {expected}'
    top = LINES.index(expected) - marked[0]
    for n, line in enumerate(text):
        want = LINES[top + n]
        if want[0] == '-':
            if len(line) != 32 or line.strip().strip('-') != f' {want[1:]} ' or line[0] != ' ' or line[31] != ' ':
                return f'heading {want}: {line!r}'
        elif not line.upper().startswith(' ' + want): return f'line {n}: {line!r} instead of {want}'
    if LINES[LINES.index(expected) - 1][0] == '-' and marked[0] == 0: return f'{expected}: heading not visible'
    return ''

pos = ITEMS.index('D1:')
for key, step in (('down', 1), ('up', -1)):
    bad = [look(ITEMS[pos])]
    for _ in range(2 * len(ITEMS)):
        m.press(key, 1, 2)
        pos = (pos + step) % len(ITEMS)
        bad.append(look(ITEMS[pos]))
    bad = [b for b in bad if b]
    check(not bad, f'{key}: all {len(ITEMS)} items twice, headings in place {bad[:3]}')

def show(item):
    global pos
    while pos != ITEMS.index(item):
        m.press('down', 1, 2); pos = (pos + 1) % len(ITEMS)
    print(m.text())
if '-v' in sys.argv: show('COLD START'); show('CPU SPEED'); show('EXIT TO NEXT')

print('TEST_A8_MENU:', 'PASS' if not fails else f'{fails} FAILED')
sys.exit(1 if fails else 0)
