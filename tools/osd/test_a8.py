"""Firmware test (tools/osd/osd_a8.asm) in the system model a8model:
boot ROM copy, menu, ATR loading from a FAT32 image, SIO disk emulation (read, status, write, PERCOM),
CAR loading."""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from a8model import A8OSD, SioHandler
from sdmodel import make_fat32, SDCard

fails = 0
def check(cond, what):
    global fails
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond: fails += 1

def atr(nsec, ss):
    data = bytearray()
    for n in range(1, nsec + 1):
        sz = 128 if (ss == 128 or n <= 3) else 256
        data += bytes(((n * 7 + i) ^ (n >> 8)) & 0xFF for i in range(sz))
    par = len(data) // 16
    hdr = bytes([0x96, 0x02, par & 0xFF, (par >> 8) & 0xFF, ss & 0xFF, ss >> 8, par >> 16]) + bytes(9)
    return hdr + bytes(data)

def sector(img, n, ss):
    if ss == 128 or n <= 3:
        o = 16 + (n - 1) * 128; return img[o:o + 128]
    o = 16 + 384 + (n - 4) * 256; return img[o:o + 256]

A1 = atr(40, 128)
A2 = atr(12, 256)
CAR = b'CART' + bytes([0, 0, 0, 1]) + bytes(8) + bytes((i * 3) & 0xFF for i in range(8192))
def xseg(start, data, hdr=False):
    end = start + len(data) - 1
    return (b'\xff\xff' if hdr else b'') + bytes([start & 255, start >> 8, end & 255, end >> 8]) + bytes(data)
XDATA = bytes((i * 13 + 5) & 0xFF for i in range(1000))
XEX = (xseg(0x3000, XDATA, True) + xseg(0x2000, [0xA9, 0x42, 0x8D, 0x00, 0x06, 0x4C, 0x05, 0x20])
       + xseg(0x2100, [0xEE, 0x01, 0x06, 0x60]) + xseg(0x02E2, [0x00, 0x21])
       + xseg(0x02E0, [0x00, 0x20], True))
def chunk(t, data=b'', aux=0):
    return t + bytes([len(data) & 255, len(data) >> 8, aux & 255, aux >> 8]) + bytes(data)
CREC = bytes([0x55, 0x55, 0xFC]) + bytes((i * 7 + 1) & 255 for i in range(12))
CAS = (chunk(b'FUJI', b'test') + chunk(b'baud', aux=600) + chunk(b'data', CREC, aux=30)
       + chunk(b'fsk ', bytes([10, 0, 20, 0, 30, 0])) + chunk(b'baud', aux=1200)
       + chunk(b'data', b'\x01\x02\x03', aux=5))
img = make_fat32({'TEST.CAS': CAS, 'PROG.XEX': XEX, 'GAME.ATR': A1, 'DD.ATR': A2, 'TEST.CAR': CAR, 'README.TXT': b'hello'},
                 subdir='ATARI', total_mb=64, fragment=True)
sd = SDCard(img)
m = A8OSD(sd)

# ---- boot: boot ROM -> SRAM, Atari released ----------------------------------------
m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=400)
check(m.sram[0x114000:0x118000] == m.boot[0:0x4000], 'XL OS copied to $114000')
check(m.sram[0x110000:0x112000] == m.boot[0x4000:0x6000], 'BASIC copied to $110000')
check(m.sio.div == 93, 'SIO divisor 93 (19200 baud)')
check(m.cfg[0x13] == 0x11 and m.cfg[0x11] == 1, 'default config: 128K, stereo, VBXE $D640')

# ---- SIO without image: no answer ----------------------------------------------------
m.sio.command(0x31, 0x53, 0, 0)
m.frames(3)
check(m.sio.got == [], 'D1 empty: no answer')

# ---- menu ------------------------------------------------------------------------------
def open_menu():
    m.press('f12')
    return 'D1:' in m.text().upper()
check(open_menu(), 'F12 opens the menu')
check(m.ctrl & 0x21 == 0x21, 'menu: OSD on, Atari paused')

def _cur_list_row(m):
    for r, l in enumerate(m.text().split('\n')):
        if r >= 2 and any(c.islower() for c in l): return r
    return 2

def _move_to(m, r):
    c = _cur_list_row(m)
    for _ in range(abs(r - c)): m.press('down' if r > c else 'up', 1, 1)

def pick(name):
    t = m.text().split('\n')
    for r, line in enumerate(t):
        if name in line.upper():
            _move_to(m, r)
            m.press('enter', 2, 2)
            return True
    print(m.text())
    return False

m.press('enter', 2, 3)                    # D1 -> file list
m.frames(30)
check('GAME.ATR' in m.text() and 'DD.ATR' in m.text() and 'TEST.CAR' not in m.text(), 'file list D1 (ATR only)')
pick('GAME.ATR')
m.run_until(lambda: 'GAME' in m.text().split('\n')[2].upper() and 'SCANLINES' in m.text().upper(), limit_frames=3000)
m.frames(5)
check(m.sram[0x300000:0x300000 + len(A1)] == A1, 'GAME.ATR in SRAM $300000')
check(m.ram[0x400] & 1 == 1 and m.ram[0x401] == 0 and m.ram[0x402] | (m.ram[0x403] << 8) == 40,
      'drive table D1: 40 sectors of 128')

m.press('down', 1, 1)                     # D2: DD.ATR
m.press('enter', 2, 3)
m.frames(30)
pick('DD.ATR')
m.run_until(lambda: 'DD' in m.text().split('\n')[3].upper() and 'SCANLINES' in m.text().upper(), limit_frames=3000)
m.frames(5)
check(m.sram[0x330000:0x330000 + len(A2)] == A2, 'DD.ATR in SRAM $330000')
check(m.ram[0x411] == 1 and m.ram[0x412] | (m.ram[0x413] << 8) == 12, 'drive table D2: 12 sectors of 256')

m.press('f12')                            # close
check(m.ctrl & 0x21 == 0, 'menu closed, Atari runs')

# ---- SIO --------------------------------------------------------------------------------
def transact(dev, cmd, a1, a2, n, data=None):
    m.sio.got = []
    m.sio.command(dev, cmd, a1, a2)
    if data is not None:
        m.run_until(lambda: len(m.sio.got) >= 1, limit_frames=50, step=50)
        m.sio.data(data)
    m.run_until(lambda: len(m.sio.got) >= n, limit_frames=100, step=100)
    m.run(2000)
    return m.sio.got

g = transact(0x31, 0x52, 1, 0, 2 + 128 + 1)
check(g[:2] == [0x41, 0x43] and bytes(g[2:130]) == sector(A1, 1, 128) and g[130] == SioHandler.cksum(g[2:130]),
      'D1 read sector 1')
g = transact(0x31, 0x52, 40, 0, 131)
check(bytes(g[2:130]) == sector(A1, 40, 128), 'D1 read sector 40')
g = transact(0x31, 0x52, 41, 0, 2)
check(g[:2] == [0x41, 0x45], 'D1 read sector 41 -> error')
g = transact(0x31, 0x53, 0, 0, 2 + 4 + 1)
check(g[:2] == [0x41, 0x43] and g[2:6] == [0x00, 0xFF, 0xE0, 0x00], 'D1 status (single density)')
g = transact(0x32, 0x53, 0, 0, 7)
check(g[2] == 0x20, 'D2 status (double density)')
g = transact(0x32, 0x52, 2, 0, 131)
check(bytes(g[2:130]) == sector(A2, 2, 256), 'D2 read sector 2 (128 bytes)')
g = transact(0x32, 0x52, 4, 0, 2 + 256 + 1)
check(bytes(g[2:258]) == sector(A2, 4, 256) and g[258] == SioHandler.cksum(g[2:258]), 'D2 read sector 4 (256 bytes)')
g = transact(0x32, 0x52, 12, 0, 259)
check(bytes(g[2:258]) == sector(A2, 12, 256), 'D2 read sector 12')
new = bytes((255 - i) for i in range(128))
g = transact(0x31, 0x57, 5, 0, 3, data=new)
check(g[:3] == [0x41, 0x41, 0x43], 'D1 write sector 5: A A C')
g = transact(0x31, 0x52, 5, 0, 131)
check(bytes(g[2:130]) == new, 'D1 read back sector 5')
new2 = bytes((i * 5) & 0xFF for i in range(256))
g = transact(0x32, 0x50, 7, 0, 3, data=new2)
g = transact(0x32, 0x52, 7, 0, 259)
check(bytes(g[2:258]) == new2, 'D2 put + read back sector 7 (256 bytes)')
g = transact(0x31, 0x4E, 0, 0, 2 + 12 + 1)
check(g[:2] == [0x41, 0x43] and g[2] == 40 and g[8] == 0x00 and g[9] == 0x80, 'D1 PERCOM')
bad = [0x31, 0x52, 1, 0]
m.sio.got = []
for i, b in enumerate(bad + [0x00]): m.sio.rx.append((i + 1, b))
m.sio.rx.append((5, 0))
m.frames(3)
check(m.sio.got == [], 'bad command checksum: no answer')
g = transact(0x33, 0x53, 0, 0, 0)
m.frames(3)
check(m.sio.got == [], 'D3 empty: no answer')

# ---- cartridge ---------------------------------------------------------------------------
check(open_menu(), 'menu again')
def cur_row():
    for r, line in enumerate(m.text().split('\n')):
        if r >= 1 and any(c.islower() for c in line): return r
    return -1
while cur_row() != 6: m.press('down', 1, 1)
m.press('enter', 2, 3)
m.frames(30)
check('TEST.CAR' in m.text() and 'GAME.ATR' not in m.text(), 'file list cartridge')
n0 = len(m.ctrl_log)
pick('TEST.CAR')
m.run_until(lambda: m.ctrl & 0x21 == 0, limit_frames=3000)
check(m.sram[0x200000:0x202000] == CAR[16:], 'CAR data in SRAM $200000')
check(m.cfg[0x15] == 0x01, 'cartridge type 1 -> mode $01 (8K)')
check(any(v & 2 for _, v in m.ctrl_log[n0:]), 'cold start after loading the cartridge')

# ---- RESET button: cold start with the base RAM cleared ----------------------------
m.run_until(lambda: m.ctrl & 2 == 0, limit_frames=100)
m.sram[0x033D:0x0340] = bytes([0x5C, 0x93, 0x25])     # AltirraOS power-up bytes (warm start marker)
m.sram[0x8000] = 0x55
n0 = len(m.ctrl_log)
m.press('reset', 3, 3)
m.run_until(lambda: m.ctrl & 2 == 0 and len(m.ctrl_log) > n0 + 1, limit_frames=200)
check(any(v & 2 for _, v in m.ctrl_log[n0:]), 'RESET button -> Atari reset')
check(m.sram[0x033D:0x0340] == bytes(3) and m.sram[0x8000] == 0, 'cold start clears the base RAM')
check(m.sram[0x114000:0x118000] == m.boot[0:0x4000], 'OS ROM kept')

# ---- XEX in D1: virtual boot disk, cold start without BASIC -------------------------------
check(open_menu(), 'menu for XEX')
while cur_row() != 2: m.press('up', 1, 1)
m.press('enter', 2, 3)
m.frames(30)
check('PROG.XEX' in m.text() and 'GAME.ATR' in m.text(), 'file list D1 (ATR and XEX)')
n0 = len(m.ctrl_log)
cfg1_log = []
pick('PROG.XEX')
for _ in range(400):
    m.frames(1)
    cfg1_log.append(m.cfg[0x13])
    if m.ctrl & 0x23 == 0 and len(cfg1_log) > 80: break
check(m.ctrl & 0x21 == 0, 'XEX in D1: menu closed, Atari runs')
check(any(v & 2 for _, v in m.ctrl_log[n0:]), 'XEX: cold start')
check(m.cfg[0x13] & 0x20 == 0x20, 'XEX: OPTION held when the Atari starts')
m.frames(70)
check(m.cfg[0x13] == 0x11, 'XEX: OPTION released after ~60 frames, settings unchanged')
nsec = 3 + (len(XEX) + 127) // 128
check(m.ram[0x400] & 1 == 1 and m.ram[0x401] == 0 and m.ram[0x402] | (m.ram[0x403] << 8) == nsec,
      f'drive table D1: XEX as {nsec} sectors of 128')
disk = bytes(m.sram[0x300000:0x300000 + 16 + nsec * 128])
check(disk[0:2] == b'\x96\x02' and disk[16 + 9:16 + 12] == bytes([len(XEX) & 255, len(XEX) >> 8, 0])
      and disk[400:400 + len(XEX)] == XEX, 'virtual disk: header, loader with length, file from sector 4')

# Atari side: boot sectors -> $0700, JSR $0706, SIOV served from the virtual disk
from cpu6502 import CPU
amem = bytearray(65536)
amem[0x0700:0x0880] = disk[16:16 + 384]
amem[0xF000:0xF006] = bytes([0x20, 0x06, 0x07, 0x4C, 0x03, 0xF0])   # JSR $0706 / JMP *
amem[0xFFFC:0xFFFE] = bytes([0x00, 0xF0])
amem[0xE459] = 0x60                                                    # SIOV: RTS (served below)
sio_reads = []
def a_rd(a):
    if a == 0xE459:
        dev, cmd = amem[0x300] + amem[0x301] - 1, amem[0x302]
        n = amem[0x30A] | (amem[0x30B] << 8)
        buf = amem[0x304] | (amem[0x305] << 8)
        ok = dev == 0x31 and cmd == 0x52 and amem[0x303] == 0x40 and 1 <= n <= nsec and amem[0x308] == 128
        if ok:
            amem[buf:buf + 128] = disk[16 + (n - 1) * 128:16 + n * 128]
        sio_reads.append(n)
        amem[0x303] = 1 if ok else 0x8A
    return amem[a]
def a_wr(a, v): amem[a] = v
cpu = CPU(a_rd, a_wr)
cpu.port_en = False
for _ in range(3000000):
    cpu.cycle()
    if amem[0x600] == 0x42: break
check(amem[0x600] == 0x42, 'XEX loader: RUNAD called')
check(amem[0x601] == 1, 'XEX loader: INITAD called once')
check(bytes(amem[0x3000:0x3000 + len(XDATA)]) == XDATA, 'XEX loader: data segment at $3000')
check(sio_reads == list(range(4, nsec + 1)), 'XEX loader: sectors 4..%d read in order' % nsec)

# ---- cassette ------------------------------------------------------------------------------
CLK = 28359375
def decode(played, t0=0):
    """tape words -> list of ('gap', cycles) / ('byte', value, bit cycles) / ('fsk', level, cycles)"""
    out = []; i = 0
    w = [(l, d + 1) for (c, l, d) in played if c >= t0]
    return w
def bytes_8n1(words, bit):
    """8N1 bytes from consecutive words of one bit each"""
    res = []; i = 0
    while i + 10 <= len(words) and all(d == bit + 1 for _, d in words[i:i + 10]):
        bits = [l for l, _ in words[i:i + 10]]
        if bits[0] != 0 or bits[9] != 1: break
        res.append(sum(b << k for k, b in enumerate(bits[1:9]))); i += 10
    return res, i

check(open_menu(), 'menu for the cassette')
while cur_row() != 7: m.press('down', 1, 1)
m.press('enter', 2, 3)
m.frames(30)
check('TEST.CAS' in m.text() and 'GAME.ATR' not in m.text(), 'file list cassette (CAS only)')
pick('TEST.CAS')
m.run_until(lambda: 'INSERT ONLY' in m.text().upper(), limit_frames=3000)
check(bytes(m.sram[0x3C0000:0x3C0000 + len(CAS)]) == CAS, 'CAS in SRAM $3C0000')
m.press('break', 2, 3)
m.run_until(lambda: 'SCANLINES' in m.text().upper(), limit_frames=100)
m.frames(3)
row6 = m.text().split('\n')[7].upper()
check('TEST' in row6 and '1X' in row6, 'menu shows the cassette and 1X')
m.press('f12')
check(m.ctrl & 0x21 == 0, 'menu closed (insert only, no cold start)')
n0 = len(m.tape.pushes)
m.frames(20)
check(len(m.tape.pushes) == n0, 'motor off: nothing played')
m.tape.motor = 1
m.run_until(lambda: any(a == 0 for _, a in m.tape.markers), limit_frames=6000, step=2000)
check(m.tape.markers[0][1] == 1 and m.tape.markers[-1][1] == 0, 'tape: marker active at the start, inactive at the end')
check(all(mo for _, mo in m.tape.pushes), 'tape: words only pushed with the motor on')
w = decode(m.tape.played)
gap = 0
while w[gap][0] == 1 and w[gap][1] != CLK // 600 + 1: gap += 1
check(sum(d for _, d in w[:gap]) - gap == 30 * 28359, 'data chunk: 30 ms gap (level 1)')
b, n = bytes_8n1(w[gap:], CLK // 600)
check(bytes(b) == CREC, 'data chunk: bytes 8N1 at 600 baud')
f = w[gap + n:gap + n + 3]
check(f == [(0, 28360 + 1), (1, 56720 + 1), (0, 85080 + 1)], 'fsk chunk: durations and alternating levels')
r = w[gap + n + 3:]
check(r[0] == (1, 5 * 28359 + 1), 'second data chunk: 5 ms gap')
b2, _ = bytes_8n1(r[1:], CLK // 1200)
check(bytes(b2) == b'\x01\x02\x03', 'second data chunk: 1200 baud (baud chunk)')

# 2x: speed on the CASSETTE row, file picked again = rewind
check(open_menu(), 'menu for 2x')
while cur_row() != 7: m.press('down', 1, 1)
m.press('right', 1, 3)
check('2X' in m.text().split('\n')[7].upper(), 'RIGHT: tape speed 2X')
m.press('enter', 2, 3)
m.frames(30)
pick('TEST.CAS')
m.run_until(lambda: 'INSERT ONLY' in m.text().upper(), limit_frames=3000)
m.press('break', 2, 3)
m.run_until(lambda: 'SCANLINES' in m.text().upper(), limit_frames=100)
t0 = m.cyc
m.tape.markers = []
m.press('f12')
m.run_until(lambda: any(a == 0 for _, a in m.tape.markers), limit_frames=6000, step=2000)
w = decode(m.tape.played, t0)
gap = 0
while w[gap][0] == 1 and w[gap][1] != (CLK // 600) // 2 + 1: gap += 1
b, n = bytes_8n1(w[gap:], (CLK // 600) // 2)
check(bytes(b) == CREC and sum(d for _, d in w[:gap]) - gap == (30 * 28359) // 2,
      'rewind + 2x: same bytes, half bit time and gap')

# boot from tape: cold start with OPTION + START + SPACE
check(open_menu(), 'menu for the cassette boot')
while cur_row() != 7: m.press('down', 1, 1)
m.press('enter', 2, 3)
m.frames(30)
n0 = len(m.ctrl_log)
pick('TEST.CAS')
m.run_until(lambda: 'INSERT ONLY' in m.text().upper(), limit_frames=3000)
m.press('enter', 2, 1)
m.run_until(lambda: m.ctrl & 0x23 == 0 and len(m.ctrl_log) > n0 + 2, limit_frames=400)
check(any(v & 2 for _, v in m.ctrl_log[n0:]), 'cassette boot: cold start')
check(m.cfg[0x13] & 0xE0 == 0xE0, 'cassette boot: OPTION, START and SPACE held')
m.frames(130)
check(m.cfg[0x13] == 0x11, 'cassette boot: keys released, settings unchanged')

print('TEST_A8:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
