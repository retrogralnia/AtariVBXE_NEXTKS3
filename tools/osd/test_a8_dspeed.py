"""Firmware test: DISK SPEED (1X / 2X / 3X): register $D036, answers at the speed of the command,
command $3F (US Doubler), menu item, DISKSPEED= in SETUP.CFG."""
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
def cfgtext():
    f = Fat(img)
    e = f.find(f.find(f.root, b'ATARI      ')[2], b'SETUP   CFG')
    return b''.join(bytes(f.clus(x)) for x in f.chain(e[2]))[:e[3]]
def row(name):
    for _ in range(60):
        for line in m.text().split('\n')[1:]:
            if any(c.islower() for c in line):
                if name in line.upper(): return line.upper()
                break
        m.press('down', 1, 1)
    return ''
def access(cmd, sec, n, data=None, dev=0x31):
    m.sio.got = []
    m.sio.tx_divs = []
    m.sio.command(dev, cmd, sec & 255, sec >> 8)
    if data is not None:
        m.run_until(lambda: len(m.sio.got) >= 1, limit_frames=50, step=50)
        m.sio.data(data)
    m.run_until(lambda: len(m.sio.got) >= n, limit_frames=100, step=100)
    m.run(6000)
    global one_speed
    if len(set(m.sio.tx_divs)) > 1 or (m.sio.tx_divs and m.sio.tx_divs[0] != m.sio.div): one_speed = False
    return m.sio.got

m = boot()
m.ram[0x400:0x404] = bytes([1, 0, 720 & 255, 720 >> 8])
check(m.sio_fast == 0 and b'DISKSPEED=1X\r\n' in cfgtext(), 'default: 1X, POKEY divisor unchanged')

one_speed = True
def speeds(want, index, name):
    """want: measured bit time -> divisor of the answer"""
    for measured, div in want.items():
        m.sio.atari_div = measured
        got = access(0x52, 5, 131)
        ok = got[:2] == [0x41, 0x43] and len(got) == 131 and got[-1] == m.sio.cksum(got[2:-1]) and m.sio.div == div
        got = access(0x57, 6, 3, bytes(range(128)))
        ok = ok and got == [0x41, 0x41, 0x43] and m.sio.div == div
        ok = ok and access(0x52, 6, 131)[2:130] == list(range(128))
        ok = ok and len(access(0x53, 0, 7)) == 7 and m.sio.div == div
        check(ok, f'{name}: bit time {measured} -> read, write, status with divisor {div}')
        got = access(0x3F, 0, 4 if index else 1)
        check(got == ([0x41, 0x43, index, index] if index else [0x4E]) and m.sio.div == div,
              f'{name}: command $3F -> {got}')
    check(access(0x3F, 0, 0, dev=0x32) == [], f'{name}: empty D2 stays silent')
    m.sio.atari_div = 93

speeds({93: 93, 45: 93, 29: 93}, 0, '1X')
m.press('start', 3, 10)
check('1X' in row('DISK SPEED'), 'menu: DISK SPEED 1X')
seq = []
for key in ('right', 'right', 'right', 'left'):
    m.press(key, 1, 3)
    seq.append((m.sio_fast, row('DISK SPEED').split()[-1]))
check(seq == [(16, '2X'), (8, '3X'), (0, '1X'), (8, '3X')], '2X, 3X, 1X, LEFT: 3X; register at once')

n0 = len(m.ctrl_log)
m.press('start', 3, 10)
check(not any(v & 2 for _, v in m.ctrl_log[n0:]), 'no cold start')
check(b'DISKSPEED=3X\r\n' in cfgtext(), 'SETUP.CFG: DISKSPEED=3X')
speeds({93: 93, 45: 45, 29: 29, 31: 29, 43: 45, 47: 45, 91: 93}, 8, '3X')
m = boot()
check(m.sio_fast == 8, 'restart: 3X from SETUP.CFG')
m.ram[0x400:0x404] = bytes([1, 0, 720 & 255, 720 >> 8])
m.press('start', 3, 10); row('DISK SPEED'); m.press('left', 1, 3); m.press('start', 3, 10)
check(b'DISKSPEED=2X\r\n' in cfgtext() and m.sio_fast == 16, 'SETUP.CFG: DISKSPEED=2X')
speeds({93: 93, 45: 45}, 16, '2X')

# ---- longest ROM and directory paths: every setting before the directories is kept ----
m.press('start', 3, 10)
for i in range(3):
    m.ram[0xD00 + 64 * i:0xD00 + 64 * i + 64] = b'/' + b'R' * 62 + b'\0'
    m.ram[0xA00 + 16 * i:0xA00 + 16 * i + 11] = b'LONGNAMEROM'
for i in range(4):
    for base in (0xC00, 0xF00): m.ram[base + 64 * i:base + 64 * i + 64] = b'/' + b'D' * 62 + b'\0'
row('DISK SPEED'); m.press('right', 1, 3)
m.press('start', 3, 10); m.frames(20)
t = cfgtext()
check(len(t) == 512 and b'DISKSOUND=OFF\r\nDISKSPEED=3X\r\n' in t and t.endswith(b'\r\n'), 'long paths: all settings fit into 512 bytes')

check(one_speed, 'every answer has the right speed from its first byte')
print('TEST_A8_DSPEED:', 'PASS' if not fails else f'{fails} FAILED')
sys.exit(1 if fails else 0)
