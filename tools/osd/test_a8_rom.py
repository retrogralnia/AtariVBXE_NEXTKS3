"""Firmware test: OS / BASIC ROM files, MACHINE 400/800, SETUP.CFG (create, write, read at power-up),
scrolling menu."""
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

OSXL = bytes((i * 7 + 1) & 255 for i in range(16384))
OSB = bytes((i * 11 + 3) & 255 for i in range(10240))
BASC = bytes((i * 5 + 9) & 255 for i in range(8192))
img = make_fat32({'ROMS/OSXL.ROM': OSXL, 'ROMS/OSB.ROM': OSB, 'ROMS/BASC.ROM': BASC,
                  'ROMS/BAD.BIN': bytes(5000), 'GAME.ATR': bytes(400)},
                 subdir='ATARI', total_mb=64, fragment=True)

def boot(img):
    m = A8OSD(SDCard(img))
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=600)
    return m

def cfgtext(img):
    f = Fat(img)
    at = f.find(f.root, b'ATARI      ')
    e = f.find(at[2], b'SETUP   CFG')
    if not e: return None, f, None
    return b''.join(bytes(f.clus(x)) for x in f.chain(e[2]))[:e[3]], f, e

def cur_row(m):
    for r, line in enumerate(m.text().split('\n')):
        if r >= 1 and any(c.islower() for c in line): return r
    return -1

def goto(m, item):
    """cursor to menu item (0 = COLD START) by the shorter way, so that the menu scrolls as little as possible"""
    for _ in range(80):
        d = item - m.ram[m.symbol('sel')]
        if d == 0: return True
        m.press('down' if d > 0 else 'up', 1, 1)
    return False

def item(m, n):
    """text of menu item n, which must be on the screen"""
    lines = m.symbol('mlines')
    r = next(i for i in range(40) if m.ram[lines + i] == n) + 1 - m.ram[m.symbol('mtop')]
    return m.text().upper().split('\n')[r] if 1 <= r <= 15 else 'NOT VISIBLE'

def _cur_list_row(m):
    for r, l in enumerate(m.text().split('\n')):
        if r >= 2 and any(c.islower() for c in l): return r
    return 2

def _move_to(m, r):
    c = _cur_list_row(m)
    for _ in range(abs(r - c)): m.press('down' if r > c else 'up', 1, 1)

def pick(m, name):
    t = m.text().split('\n')
    for r, line in enumerate(t):
        if name in line.upper():
            _move_to(m, r)
            m.press('enter', 2, 2)
            return True
    print(m.text())
    return False

def menu_ready(m):
    m.run_until(lambda: 'PAD MODE' in m.text().upper() or 'EXIT TO NEXT' in m.text().upper(), limit_frames=3000)
    m.frames(3)

def wait_list(m):
    m.run_until(lambda: 'BUILT-IN' in m.text().upper(), limit_frames=3000)
    m.frames(5)

def row(m, r): return m.text().split('\n')[r].upper()

# ---- power-up without SETUP.CFG: defaults, file created ---------------------------------
m = boot(img)
check(m.cfg[0x11] == 0x01 and m.cfg[0x13] == 0x11, 'no SETUP.CFG: default settings')
check(m.sram[0x119800:0x11C000] == m.boot[0x6000:0x8800], 'AltirraOS 400/800 copied to $119800')
txt, f, e = cfgtext(img)
check(txt is not None and e[3] == 512, 'SETUP.CFG created in /ATARI (512 bytes)')
if txt:
    print(txt.rstrip().decode())
    check(b'MACHINE=XL\r\n' in txt and b'OS=BUILTIN\r\n' in txt and b'BASIC=ON\r\n' in txt
          and b'RAM=1\r\n' in txt and b'TAPESPEED=1\r\n' in txt, 'SETUP.CFG: default values')
    check(f.chain(e[2]) == [e[2]] and f.fats_equal(), 'SETUP.CFG: one cluster, end of chain, FATs equal')

# ---- menu: OS file in XL mode ------------------------------------------------------------
m.press('f12')
menu_ready(m)
goto(m, 16)                                # MACHINE to MEMORY on one screen
check('MACHINE' in item(m, 13) and 'XL/XE' in item(m, 13), 'menu: MACHINE XL/XE')
check('OS' in item(m, 14) and 'ALTIRRA' in item(m, 14), 'menu: OS ALTIRRA')
check('BASIC' in item(m, 15) and 'ON' in item(m, 15) and 'ALTIRRA' in item(m, 15), 'menu: BASIC ON ALTIRRA')
goto(m, 14)
m.press('enter', 2, 3)
wait_list(m)
check('OSXL.ROM' in m.text() and 'BAD.BIN' in m.text() and 'GAME.ATR' not in m.text(),
      'OS file list starts in /ATARI/ROMS (ROM, BIN)')
pick(m, 'OSB.ROM')                         # 10K in XL mode: wrong size
m.run_until(lambda: 'WRONG ROM SIZE' in m.text().upper(), limit_frames=3000)
check(True, 'OS 10K in XL mode: WRONG ROM SIZE')
m.press('enter', 2, 3)
menu_ready(m)
check(m.sram[0x114000:0x118000] == m.boot[0:0x4000], 'wrong size: XL OS unchanged')
goto(m, 14)
m.press('enter', 2, 3)
wait_list(m)
pick(m, 'OSXL.ROM')
menu_ready(m)
check(m.sram[0x114000:0x118000] == OSXL, 'OSXL.ROM in SRAM $114000')
check('OSXL' in item(m, 14), 'menu: OS shows OSXL')

# ---- BASIC file -------------------------------------------------------------------------
goto(m, 15)
m.press('enter', 2, 3)
wait_list(m)
pick(m, 'BASC.ROM')
menu_ready(m)
check(m.sram[0x110000:0x112000] == BASC, 'BASC.ROM in SRAM $110000')
check('BASC' in item(m, 15) and 'ON' in item(m, 15), 'menu: BASIC ON BASC')
m.press('right', 1, 3)
check('OFF' in item(m, 15), 'BASIC RIGHT: OFF')
m.press('left', 1, 3)
check('ON ' in item(m, 15), 'BASIC LEFT: ON again')

# ---- machine 400/800 ----------------------------------------------------------------------
goto(m, 13)
m.press('right', 1, 3)
check('400/800' in item(m, 13), 'MACHINE RIGHT: 400/800')
check('48K' in item(m, 16), 'MEMORY: 48K default for 400/800')
check('XL/XE ONLY' in item(m, 15), 'BASIC: XL/XE ONLY in 400/800 mode')
check('ALTIRRA' in item(m, 14), 'OS (400/800 slot): ALTIRRA')
goto(m, 16)
m.press('right', 1, 3)
check('52K' in item(m, 16), 'MEMORY RIGHT: 52K')
m.press('right', 1, 3)
check('8K' in item(m, 16) and '48K' not in item(m, 16), 'MEMORY RIGHT: wraps to 8K')
m.press('left', 1, 3)
m.press('left', 1, 3)
check('48K' in item(m, 16), 'MEMORY LEFT LEFT: 48K')
goto(m, 14)
m.press('enter', 2, 3)
wait_list(m)
pick(m, 'OSB.ROM')
menu_ready(m)
check(m.sram[0x119800:0x11C000] == OSB, 'OSB.ROM (10K) in SRAM $119800')
check('OSB' in item(m, 14), 'menu: OS shows OSB')

# ---- scrolling: last items ------------------------------------------------------------------
for _ in range(30):
    if m.ram[m.symbol('sel')] == 22: break
    m.press('down', 1, 1)
m.frames(5)
t = m.text().upper()
check('EXIT TO NEXT' in t and 'VIDEO OUT' in t and 'D1:' not in t, 'menu scrolls: EXIT TO NEXT visible, D1 not')
check('EXIT' in t.split('\n')[cur_row(m)] if cur_row(m) > 0 else False, 'last item selected')
m.press('down', 1, 3)
m.frames(5)
check('- START -' in row(m, 1) and 'COLD START' in row(m, 2) and 'FDD START' in row(m, 2) and cur_row(m) == 2, 'down from the last item: back to COLD START at the top')
check('D1:' in row(m, 3), 'D1 below COLD START')

# ---- close: cold start, SETUP.CFG written ---------------------------------------------------
n0 = len(m.ctrl_log)
m.press('f12')
m.run_until(lambda: m.ctrl & 0x23 == 0 and len(m.ctrl_log) > n0 + 1, limit_frames=600)
check(any(v & 2 for _, v in m.ctrl_log[n0:]), 'menu closed: cold start')
check(m.cfg[0x11] & 0x0F == 0x0B, 'CFG0: 400/800 mode, 48K')
txt, f, e = cfgtext(img)
print(txt.rstrip().decode())
check(b'MACHINE=800\r\n' in txt and b'RAM=3\r\n' in txt and b'OS=1:/ATARI/ROMS/OSXL.ROM\r\n' in txt
      and b'OS800=1:/ATARI/ROMS/OSB.ROM\r\n' in txt and b'BASICROM=1:/ATARI/ROMS/BASC.ROM\r\n' in txt and b'BASIC=ON\r\n' in txt,
      'SETUP.CFG written: machine, memory, ROM files')
check(f.fats_equal() and e[3] == 512, 'SETUP.CFG still 512 bytes, FATs equal')

# ---- power-up again: settings and ROM files back ---------------------------------------------
m = boot(img)
check(m.cfg[0x11] & 0x0F == 0x0B, 'restart: 400/800, 48K from SETUP.CFG')
check(m.sram[0x114000:0x118000] == OSXL and m.sram[0x119800:0x11C000] == OSB and m.sram[0x110000:0x112000] == BASC,
      'restart: OSXL, OSB, BASC loaded from /ATARI/ROMS')

# ---- built-in again -------------------------------------------------------------------------
m.press('f12')
menu_ready(m)
goto(m, 16)
check('OSB' in item(m, 14), 'restart: menu shows OSB')
goto(m, 14)
m.press('enter', 2, 3)
wait_list(m)
pick(m, '<BUILT-IN>')
menu_ready(m)
check(m.sram[0x119800:0x11C000] == m.boot[0x6000:0x8800] and 'ALTIRRA' in item(m, 14), '<BUILT-IN>: AltirraOS 400/800 again')
goto(m, 13)
m.press('left', 1, 3)
check('XL/XE' in item(m, 13) and '128K' in item(m, 16), 'MACHINE back to XL/XE, 128K')
m.press('f12')
m.run_until(lambda: m.ctrl & 0x23 == 0, limit_frames=600)
txt, f, e = cfgtext(img)
check(b'MACHINE=XL\r\n' in txt and b'OS800=BUILTIN\r\n' in txt and b'OS=1:/ATARI/ROMS/OSXL.ROM\r\n' in txt, 'SETUP.CFG: OS800=BUILTIN, XL')

# ---- hand-written SETUP.CFG (short, lower case, comments) --------------------------------------
cfg = (b'; my settings\r\n  \r\nmachine = xl\r\nram=2 ; 320K\r\nspeed=16\nscanlines=on\ntapespeed=4\n'
       b'basic=off\nvbxe=2\npokey=mono\njoyswap=ON\nOS=osxl.rom\nBASICROM=nothere.rom\nFOO=1\n')
img2 = make_fat32({'SETUP.CFG': cfg, 'ROMS/OSXL.ROM': OSXL}, subdir='ATARI', total_mb=64, fragment=False)
m = boot(img2)
check(m.cfg[0x11] & 0x0F == 0x02, 'hand-written: XL, RAM 2')
check(m.cfg[0x13] == 0x22, 'hand-written: VBXE 2, mono, BASIC off')
check(m.cfg[0x14] == 16, 'hand-written: speed 16')
check(m.ctrl & 0x14 == 0x14, 'hand-written: scanlines, joystick swap')
check(m.ram[m.symbol('tspd')] == 2, 'hand-written: tape speed 4X')
check(m.sram[0x114000:0x118000] == OSXL, 'hand-written: OS file loaded')
check(m.sram[0x110000:0x112000] == m.boot[0x4000:0x6000] and m.ram[0x0A20] == 0, 'missing BASIC file: built-in BASIC')
m.press('f12')
menu_ready(m)
goto(m, 18)
m.press('right', 1, 3)
m.press('f12')
m.run_until(lambda: m.ctrl & 0x23 == 0, limit_frames=600)
txt, f, e = cfgtext(img2)
m.frames(60)
txt, f, e = cfgtext(img2)
check(e is not None and e[3] == 512 and txt.startswith(b'; ATARI XE VBXE SETUP') and b'VBXE=0\r\n' in txt and b'POKEY=MONO\r\n' in txt
      and b'SPEED=16\r\n' in txt and b'JOYSWAP=ON\r\n' in txt,
      'short SETUP.CFG (edited on a PC): written as 512 bytes, size 512, all settings in it')
m = boot(img2)
check(m.cfg[0x13] & 0x13 == 0 and m.cfg[0x14] == 16 and m.ctrl & 0x14 == 0x14, 'restart: settings from the rewritten SETUP.CFG')

print('TEST_A8_ROM:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
