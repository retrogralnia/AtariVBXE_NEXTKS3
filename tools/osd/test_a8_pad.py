"""Firmware test: Mega Drive pad START opens / closes the menu, PAD BUTTONS item (CFG2 bits 3:2),
VIDEO OUT item (CFG2 bit 4, VIDEO= in SETUP.CFG),
PADMODE in SETUP.CFG."""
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

img = make_fat32({'GAME.ATR': bytes(400)}, subdir='ATARI', total_mb=64)
def boot():
    m = A8OSD(SDCard(img))
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=600)
    return m
def cur_row(m):
    for r, line in enumerate(m.text().split('\n')):
        if r >= 1 and any(c.islower() for c in line): return r
    return -1
def cfgtext():
    f = Fat(img)
    at = f.find(f.root, b'ATARI      ')
    e = f.find(at[2], b'SETUP   CFG')
    return b''.join(bytes(f.clus(x)) for x in f.chain(e[2]))[:e[3]]

m = boot()
check(m.cfg[0x17] & 0x0C == 0, 'default: pad buttons STANDARD')
check(b'PADMODE=STD\r\n' in cfgtext(), 'SETUP.CFG: PADMODE=STD')
m.press('start', 3, 10)
check(m.ctrl & 0x21 == 0x21 and 'D1:' in m.text().upper(), 'pad START opens the menu')
for _ in range(60):
    if cur_row(m) > 0 and 'PAD MODE' in m.text().split('\n')[cur_row(m)].upper(): break
    m.press('down', 1, 1)
r = cur_row(m)
row = lambda: m.text().split('\n')[r].upper()
check('STANDARD' in row(), 'menu: PAD MODE STANDARD')
m.press('right', 1, 3)
check('A=UP' in row() and m.cfg[0x17] & 0x0C == 0x04, 'RIGHT: A=UP C=F2, CFG2 = 1 at once')
m.press('right', 1, 3)
check('A=F3' in row() and m.cfg[0x17] & 0x0C == 0x08, 'RIGHT: A=F3 C=F2, CFG2 = 2')
m.press('right', 1, 3)
check('C=UP' in row() and m.cfg[0x17] & 0x0C == 0x0C, 'RIGHT: C=UP A=F2, CFG2 = 3')
m.press('right', 1, 3)
check('STANDARD' in row() and m.cfg[0x17] & 0x0C == 0, 'RIGHT: back to STANDARD')
m.press('left', 1, 3)
check('C=UP' in row() and m.cfg[0x17] & 0x0C == 0x0C, 'LEFT from STANDARD: C=UP A=F2')
n0 = len(m.ctrl_log)
m.press('start', 3, 10)
check(m.ctrl & 0x21 == 0, 'pad START closes the menu')
check(not any(v & 2 for _, v in m.ctrl_log[n0:]), 'no cold start (pad mode needs none)')
check(b'PADMODE=CUP\r\n' in cfgtext(), 'SETUP.CFG: PADMODE=CUP')
m = boot()
check(m.cfg[0x17] & 0x0C == 0x0C, 'restart: pad mode C=UP A=F2 from SETUP.CFG')

# ---- VIDEO OUT: VGA 31 kHz / RGB 15 kHz (CFG2 bit 4), VIDEO= in SETUP.CFG ----
check(m.cfg[0x17] & 0x10 == 0 and b'VIDEO=VGA\r\n' in cfgtext(), 'default: VIDEO OUT VGA, VIDEO=VGA')
m.press('start', 3, 10)
for _ in range(60):
    if cur_row(m) > 0 and 'VIDEO OUT' in m.text().split('\n')[cur_row(m)].upper(): break
    m.press('down', 1, 1)
r = cur_row(m)
check('VGA 31KHZ' in row(), 'menu: VIDEO OUT VGA 31KHZ')
m.press('right', 1, 3)
check('RGB 15KHZ' in row() and m.cfg[0x17] & 0x1C == 0x1C, 'RIGHT: RGB 15KHZ, CFG2 bit 4 at once (pad bits kept)')
m.press('start', 3, 10)
check(b'VIDEO=RGB\r\n' in cfgtext() and b'PADMODE=CUP\r\n' in cfgtext(), 'SETUP.CFG: VIDEO=RGB')
m = boot()
check(m.cfg[0x17] & 0x1C == 0x1C, 'restart: RGB from SETUP.CFG')
m.press('start', 3, 10)
for _ in range(60):
    if cur_row(m) > 0 and 'VIDEO OUT' in m.text().split('\n')[cur_row(m)].upper(): break
    m.press('down', 1, 1)
r = cur_row(m)
m.press('left', 1, 3)
check('VGA 31KHZ' in row() and m.cfg[0x17] & 0x10 == 0, 'LEFT: back to VGA')

# ---- DISABLE UP (CFG2 bit 5), DISABLEUP= in SETUP.CFG ----
def item(name):
    for _ in range(60):
        if cur_row(m) > 0 and name in m.text().split('\n')[cur_row(m)].upper(): break
        m.press('down', 1, 1)
    return cur_row(m)
check(m.cfg[0x17] & 0x20 == 0 and b'DISABLEUP=OFF\r\n' in cfgtext(), 'default: DISABLE UP OFF')
r = item('DISABLE UP')
check('OFF' in row(), 'menu: DISABLE UP OFF')
m.press('right', 1, 3)
check(' ON' in row() and m.cfg[0x17] & 0x3C == 0x2C, 'RIGHT: ON, CFG2 bit 5 at once (other bits kept)')
n0 = len(m.ctrl_log)
m.press('start', 3, 10)
check(not any(v & 2 for _, v in m.ctrl_log[n0:]), 'no cold start')
check(b'DISABLEUP=ON\r\n' in cfgtext() and b'PADMODE=CUP\r\n' in cfgtext(), 'SETUP.CFG: DISABLEUP=ON')
m = boot()
check(m.cfg[0x17] & 0x3C == 0x2C, 'restart: DISABLE UP ON from SETUP.CFG')
m.press('start', 3, 10)
r = item('DISABLE UP')
m.press('left', 1, 3)
check('OFF' in row() and m.cfg[0x17] & 0x20 == 0, 'LEFT: OFF again')

print('TEST_A8_PAD:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
