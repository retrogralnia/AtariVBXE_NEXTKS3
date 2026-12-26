"""Firmware test: CRC16 of every read sector (hardware $D01A/$D01B) and write protection of the
card. A bit error is detected and read again; after any read problem (retry, CRC error, failed
mount) SETUP.CFG is not written until power-off, and it is only ever written into a sector that
still starts like SETUP.CFG (a wrong LBA must never hit the FAT or the MBR)."""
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

def atr(n, fill):
    return bytes([0x96, 0x02, n * 8, 0, 128, 0, 0]) + bytes(9) + bytes([fill]) * (n * 128)

HEAD = b'; ATARI XE VBXE SETUP'

def boot():
    img = make_fat32({'ONE.ATR': atr(4, 0x11), 'TWO.ATR': atr(5, 0x22)}, subdir='ATARI', total_mb=64)
    d = SDCard(img)
    m = A8OSD(d, sd2=None)
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
    m.frames(20)
    return m, d

def menu(m):
    m.press('f12')
    m.run_until(lambda: 'SCANLINES' in m.text().upper() and m.ctrl & 1, limit_frames=3000)
    m.frames(3)

def menu_ready(m):
    m.run_until(lambda: 'SCANLINES' in m.text().upper() and m.ctrl & 1, limit_frames=3000)
    m.frames(3)

def goto(m, item):
    for _ in range(80):
        if m.ram[m.symbol('sel')] == item: break
        m.press('down', 1, 1)
    m.frames(3)

def rows(m):
    return [l.strip().upper() for l in m.text().split('\n')[2:15]]

def sel_text(m):
    for l in m.text().split('\n')[2:15]:
        if any(c.islower() for c in l): return l.strip().upper()
    return ''

def open_list(m, item, marker='<EJECT>'):
    goto(m, item)
    m.press('enter', 2, 3)
    m.run_until(lambda: marker in m.text().upper(), limit_frames=3000)
    m.frames(10)

def pick(m, name):
    r = rows(m)
    i = r.index(name)
    cur = r.index(sel_text(m))
    for _ in range(abs(i - cur)): m.press('down' if i > cur else 'up', 1, 1)
    m.press('enter', 2, 2)

def change_and_close(m):
    """SCANLINES RIGHT (a saved setting), menu closed -> SETUP.CFG would be written"""
    goto(m, 14)
    m.press('right', 2, 3)
    m.frames(5)
    m.press('f12')
    m.run_until(lambda: not (m.ctrl & 1), limit_frames=3000)
    m.frames(60)

# ---- normal case: a change is written ------------------------------------------------
m, d = boot()
check(d.img.find(HEAD) >= 0, 'SETUP.CFG created at power-up')
w0 = d.writes
menu(m)
change_and_close(m)
check(d.writes == w0 + 1, 'setting changed: SETUP.CFG written (one sector)')

# ---- one bit error while loading: read again, file right, no more writes -------------
m, d = boot()
menu(m)
open_list(m, 1)
d.corrupt = {d.reads + 3}
pick(m, 'ONE.ATR')
menu_ready(m)
check(bytes(m.sram[0x300000:0x300000 + 16 + 4 * 128]) == atr(4, 0x11) and 'ERROR' not in m.text().upper(),
      'bit error (CRC) while loading: read again, ATR right in SRAM')
w0 = d.writes
change_and_close(m)
check(d.writes == w0, 'after the CRC error: SETUP.CFG not written (until power-off)')

# ---- bit errors all the time: READ ERROR with TK C5, nothing written -------------------
m, d = boot()
img_before = bytes(d.img)
menu(m)
open_list(m, 1)
d.corrupt = set(range(d.reads + 1, d.reads + 100000))
w0 = d.writes
pick(m, 'TWO.ATR')
m.run_until(lambda: 'ERROR' in m.text().upper(), limit_frames=6000)
t = m.text().upper().split('\n')
check('READ ERROR' in t[14] and t[14][15:17] == 'C5', 'CRC wrong every time: READ ERROR, TK C5')
print('   ' + t[14])
m.press('enter', 2, 3)
m.frames(10)
d.corrupt = set()
for _ in range(3):
    if 'SCANLINES' in m.text().upper(): break
    m.press('break', 2, 3)
    m.frames(20)
menu_ready(m)
change_and_close(m)
check(d.writes == w0 and bytes(d.img) == img_before, 'card in doubt: nothing written, image unchanged')

# ---- the SETUP.CFG sector holds something else: not overwritten -------------------------
m, d = boot()
p = d.img.find(HEAD)
d.img[p:p + 16] = b'NOT SETUP.CFG!!!'
w0 = d.writes
menu(m)
change_and_close(m)
check(d.writes == w0 and bytes(d.img[p:p + 16]) == b'NOT SETUP.CFG!!!',
      'sector of SETUP.CFG changed meanwhile: not overwritten')

print('TEST_A8_CRC:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
