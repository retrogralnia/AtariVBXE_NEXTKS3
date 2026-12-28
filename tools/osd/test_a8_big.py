"""Firmware test: disk images larger than one 192K SRAM slot use the slots of the
following drives (up to 768K in D1; more: test_a8_huge.py), those drives are ejected; loading a
drive whose slot is used by a big image ejects that image."""
import os, sys, random
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from a8model import A8OSD, SioHandler
from sdmodel import make_fat32, SDCard

fails = 0
def check(cond, what):
    global fails
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond: fails += 1

def atr(n, fill):
    return bytes([0x96, 0x02, (n * 8) & 0xFF, (n * 8) >> 8, 128, 0, 0]) + bytes(9) + bytes([fill]) * (n * 128)

rnd = random.Random(7)
BIG = bytes(rnd.randrange(256) for _ in range(730000))
HUGE = bytes((2 << 20) - 399)              # with header and loader 1 byte more than 2 MB
DSDD = atr(2880, 0x5A)                      # 360K
D4BIG = atr(1600, 0x33)                     # 200K: more than one slot
img = make_fat32({'BIG.XEX': BIG, 'HUGE.XEX': HUGE, 'SMALL.ATR': atr(8, 0x11),
                  'DSDD.ATR': DSDD, 'D4BIG.ATR': D4BIG}, subdir='ATARI', total_mb=64)
m = A8OSD(SDCard(img))
m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)

def menu():
    m.press('f12')
    m.run_until(lambda: 'PAD MODE' in m.text().upper() and m.ctrl & 1, limit_frames=3000)
    m.frames(3)

def close():
    m.press('f12')
    m.run_until(lambda: m.ctrl & 1 == 0, limit_frames=900)
    m.frames(5)

def goto(item):
    for _ in range(80):
        if m.ram[m.symbol('sel')] == item: break
        m.press('down', 1, 1)
    m.frames(3)

def rows():
    return [l.strip().upper() for l in m.text().split('\n')[2:15]]

def sel_text():
    for l in m.text().split('\n')[2:15]:
        if any(c.islower() for c in l): return l.strip().upper()
    return ''

def load(item, name, limit=60000):
    goto(item)
    m.press('enter', 2, 3)
    m.run_until(lambda: '<EJECT>' in m.text().upper(), limit_frames=3000)
    m.frames(10)
    r = rows()
    i = r.index(name)
    cur = r.index(sel_text())
    for _ in range(abs(i - cur)): m.press('down' if i > cur else 'up', 1, 1)
    m.press('enter', 2, 2)
    m.run_until(lambda: 'TOO LARGE' in m.text().upper() or (m.ctrl & 1 == 0)
                or ('PAD MODE' in m.text().upper() and 'LOADING' not in m.text().upper()),
                limit_frames=limit)
    m.frames(5)
    return 'TOO LARGE' in m.text().upper()

def drv(d, off=0):
    return m.ram[0x400 + 16 * d + off]

def sector(dev, n):
    s = m.sio
    s.got.clear()
    s.command(0x31 + dev, 0x52, n & 0xFF, n >> 8)
    m.run(SioHandler.BYTE_CYC * 200 + 200000)
    g = s.got
    if len(g) < 131 or g[0] != 0x41 or g[1] != 0x43: return None
    data = bytes(g[2:130])
    return data if SioHandler.cksum(data) == g[130] else 'cksum'

menu()
load(2, 'SMALL.ATR')                       # D2
check(drv(1) & 1 == 1, 'D2: small ATR loaded')
big = load(1, 'BIG.XEX', limit=120000)     # D1: 730000 bytes
check(not big, 'XEX 730000 bytes accepted')
check(bytes(m.sram[0x300000 + 400:0x300000 + 400 + len(BIG)]) == BIG, 'whole XEX in SRAM (D1..D4 slots)')
nsec = (len(BIG) + 127) // 128 + 3
check(drv(0, 2) | drv(0, 3) << 8 == nsec, 'D1: %d sectors' % nsec)
check(drv(0, 12) == 4, 'D1 uses 4 slots')
check(drv(1) & 1 == 0, 'D2 ejected (slot used by D1)')
if m.ctrl & 1: close()
m.frames(200)
last = BIG[(nsec - 4) * 128:]
d = sector(0, nsec)
check(d is not None and d[:len(last)] == last, 'SIO: last sector = end of the file')
n = 1537                                    # first sector behind the first 192K slot
d = sector(0, n)
check(d == BIG[(n - 4) * 128:(n - 3) * 128], 'SIO: sector %d (second slot)' % n)

menu()
too = load(3, 'DSDD.ATR')                  # D3: 360K -> D3 + D4; D1 reaches into D3 -> ejected
check(not too, 'ATR 360K accepted in D3')
check(drv(2) & 1 == 1 and drv(2, 12) == 2, 'D3 uses 2 slots')
check(drv(0) & 1 == 0, 'D1 (big XEX) ejected, D3 overwrote its slot')
check(bytes(m.sram[0x360000:0x360000 + len(DSDD)]) == DSDD, '360K ATR in SRAM')
menu() if not m.ctrl & 1 else None
check(load(1, 'HUGE.XEX'), 'XEX of more than 2 MB: FILE TOO LARGE')
m.press('enter', 2, 5)
m.frames(20)
if not m.ctrl & 1: menu()
check(load(4, 'D4BIG.ATR'), 'ATR 200K in D4: FILE TOO LARGE')

print('TEST_A8_BIG:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
