"""Firmware test: each kind of file list remembers its directory and cursor; the directories are
written to SETUP.CFG (DIRDISK, DIRCART, DIRCAS, DIRROM) and used again after a restart."""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from a8model import A8OSD
from sdmodel import make_fat32, SDCard
from fatcheck import Fat

fails = 0
def check(cond, what):
    global fails
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond: fails += 1

def atr(n):
    return bytes([0x96, 0x02, n * 8, 0, 128, 0, 0]) + bytes(9) + bytes(n * 128)

img = make_fat32({'TOP.ATR': atr(1), 'GAMES/A.ATR': atr(2), 'GAMES/SUB/X.ATR': atr(3),
                  'GAMES/SUB/Y.ATR': atr(4), 'GAMES/SUB/Z.ATR': atr(5), 'CART.CAR': bytes(8208),
                  'ROMS/OSXL.ROM': bytes(16384), 'ROMS/MORE/OTHER.ROM': bytes(16384)},
                 subdir='ATARI', total_mb=64, fragment=True)

def boot():
    m = A8OSD(SDCard(img))
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=600)
    return m

def cfgtext():
    f = Fat(img)
    at = f.find(f.root, b'ATARI      ')
    e = f.find(at[2], b'SETUP   CFG')
    return b''.join(bytes(f.clus(x)) for x in f.chain(e[2]))[:e[3]]

def menu(m):
    m.press('f12')
    m.run_until(lambda: 'SCANLINES' in m.text().upper(), limit_frames=3000)
    m.frames(3)

def menu_ready(m):
    m.run_until(lambda: 'SCANLINES' in m.text().upper() and m.ctrl & 1, limit_frames=3000)
    m.frames(3)

def goto(m, item):
    for _ in range(80):
        if m.ram[m.symbol('sel')] == item: break
        m.press('down', 1, 1)
    m.frames(3)

def open_list(m, item, marker):
    goto(m, item)
    m.press('enter', 2, 3)
    m.run_until(lambda: marker in m.text().upper(), limit_frames=3000)
    m.frames(10)

def rows(m):
    return [l.strip().upper() for l in m.text().split('\n')[2:15]]

def sel_text(m):
    for l in m.text().split('\n')[2:15]:
        if any(c.islower() for c in l): return l.strip().upper()
    return ''

def pick(m, name):
    r = rows(m)
    i = r.index(name)
    cur = r.index(sel_text(m))
    key = 'down' if i > cur else 'up'
    for _ in range(abs(i - cur)): m.press(key, 1, 1)
    m.press('enter', 2, 2)

m = boot()
menu(m)
open_list(m, 1, '<EJECT>')
check('TOP.ATR' in rows(m) and 'GAMES/' in rows(m), 'D1: starts in /ATARI')
pick(m, 'GAMES/')
m.run_until(lambda: 'SUB/' in m.text().upper(), limit_frames=3000)
m.frames(10)
pick(m, 'SUB/')
m.run_until(lambda: 'Y.ATR' in m.text().upper(), limit_frames=3000)
m.frames(10)
pick(m, 'Y.ATR')
menu_ready(m)
check(m.sram[0x300000:0x300000 + 16 + 4 * 128] == atr(4), 'D1: Y.ATR from /ATARI/GAMES/SUB loaded')

open_list(m, 2, '<EJECT>')                 # D2: same kind of list
check('X.ATR' in rows(m) and 'TOP.ATR' not in rows(m), 'D2: opens in /ATARI/GAMES/SUB')
check(sel_text(m) == 'Y.ATR', 'D2: cursor on Y.ATR again')
pick(m, '../')
m.run_until(lambda: 'A.ATR' in m.text().upper(), limit_frames=3000)
m.frames(10)
check('A.ATR' in rows(m) and 'SUB/' in rows(m), '..: back in /ATARI/GAMES')
m.press('break', 2, 3)
menu_ready(m)

open_list(m, 5, '<EJECT>')                 # cartridge: own directory
check('CART.CAR' in rows(m) and 'GAMES/' in rows(m), 'CARTRIDGE: starts in /ATARI (own kind)')
m.press('break', 2, 3)
menu_ready(m)

open_list(m, 8, '<BUILT-IN>')              # OS: /ATARI/ROMS
check('OSXL.ROM' in rows(m) and 'MORE/' in rows(m), 'OS: starts in /ATARI/ROMS')
pick(m, 'MORE/')
m.run_until(lambda: 'OTHER.ROM' in m.text().upper(), limit_frames=3000)
m.frames(10)
m.press('break', 2, 3)
menu_ready(m)

m.press('f12')
m.run_until(lambda: m.ctrl & 0x21 == 0, limit_frames=600)
txt = cfgtext()
print(txt.rstrip().decode())
check(b'DIRDISK=/ATARI/GAMES\r\n' in txt, 'SETUP.CFG: DIRDISK=/ATARI/GAMES')
check(b'DIRROM=/ATARI/ROMS/MORE\r\n' in txt, 'SETUP.CFG: DIRROM=/ATARI/ROMS/MORE')
check(b'DIRCART=/ATARI\r\n' in txt and b'DIRCAS=\r\n' in txt, 'SETUP.CFG: cartridge /ATARI (opened), cassette empty (never opened)')

# ---- restart: lists open in the saved directories -------------------------------------------
m = boot()
menu(m)
open_list(m, 1, '<EJECT>')
check('A.ATR' in rows(m) and 'SUB/' in rows(m), 'restart: D1 opens in /ATARI/GAMES')
pick(m, '../')
m.run_until(lambda: 'TOP.ATR' in m.text().upper(), limit_frames=3000)
m.frames(10)
pick(m, '../')
m.run_until(lambda: 'ATARI/' in m.text().upper(), limit_frames=3000)
m.frames(10)
check('ATARI/' in rows(m), '.. twice: root directory')
m.press('break', 2, 3)
menu_ready(m)
open_list(m, 8, '<BUILT-IN>')
check('OTHER.ROM' in rows(m), 'restart: OS list opens in /ATARI/ROMS/MORE')
m.press('break', 2, 3)
menu_ready(m)
m.press('f12')
m.run_until(lambda: m.ctrl & 0x21 == 0, limit_frames=600)
check(b'DIRDISK=/\r\n' in cfgtext(), 'SETUP.CFG: DIRDISK=/ (root)')

# ---- unknown directory in SETUP.CFG: default ------------------------------------------------------
img2 = make_fat32({'SETUP.CFG': b'DIRCAS=/NOPE/GONE\nDIRDISK=/atari/games/sub\n', 'T.CAS': b'FUJI',
                   'GAMES/SUB/X.ATR': atr(3)}, subdir='ATARI', total_mb=64)
img = img2
m = boot()
menu(m)
open_list(m, 6, '<EJECT>')
check('T.CAS' in rows(m), 'DIRCAS=/NOPE/GONE: cassette list in /ATARI')
m.press('break', 2, 3)
menu_ready(m)
open_list(m, 1, '<EJECT>')
check('X.ATR' in rows(m), 'hand-written DIRDISK (lower case): /ATARI/GAMES/SUB')

print('TEST_A8_DIR:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
