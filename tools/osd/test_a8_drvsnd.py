"""Firmware test: drive sound register $D035 (head steps per disk access), DISK SOUND menu item
(CFG2 bits 7:6), DISKSOUND= in SETUP.CFG."""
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

m = boot()
def drive(d, sectors, dd=0):
    a = 0x400 + 16 * d
    m.ram[a:a + 4] = bytes([1, dd, sectors & 255, sectors >> 8])
def access(d, sec, cmd=0x52, n=131, data=None, limit=100):
    """steps written for one command, answer bytes"""
    n0 = len(m.drive_log)
    m.sio.got = []
    m.sio.command(0x31 + d, cmd, sec & 255, sec >> 8)
    if data is not None:
        m.run_until(lambda: len(m.sio.got) >= 1, limit_frames=50, step=50)
        m.sio.data(data)
    m.run_until(lambda: len(m.sio.got) >= n, limit_frames=limit, step=100)
    m.run(2000)
    return [v for _, v in m.drive_log[n0:]], m.sio.got

# ---- head steps ----
drive(0, 720); drive(1, 1040); drive(2, 720, 1)
for d, spt, last, n in ((0, 18, 720, 131), (1, 26, 1040, 131), (2, 18, 720, 259)):
    pos, ok = 0, True
    for sec in (1, spt, spt + 1, 5 * spt, 5 * spt + 1, 360, 361, last, last - spt, 4):
        t = (sec - 1) // spt
        steps, got = access(d, sec, n=n if sec > 3 else 131)
        want = abs(t - pos) | (0x80 if t == 0 and pos else 0)
        if steps != [want] or got[:2] != [0x41, 0x43]:
            ok = False; print('sector', sec, 'steps', steps, 'expected', want, got[:2])
        pos = t
    check(ok, f'D{d + 1}: {last} sectors, {spt} per track: steps = track distance')
access(0, 181); access(1, 1)
check(access(0, 181)[0] == [0], 'D1 and D2 keep their own track; same track: no step')
check(access(0, 721, n=2)[0] == [], 'sector out of range: no sound')
check(access(0, 0, cmd=0x53, n=7)[0] == [], 'status: no sound')
steps, got = access(0, 199, cmd=0x57, n=3, data=bytes(128))
check(steps == [1] and got[-1] == 0x43, 'write sector: 1 step, C')
access(0, 1)
steps, got = access(0, 0, cmd=0x21, limit=600)
check(steps == [0, 39] and access(0, 720)[0] == [0], 'format: over all 40 tracks')
drive(3, 6000)
check(access(3, 6000)[0][0] <= 40, 'big image: never more than 40 steps')

# ---- menu, SETUP.CFG ----
check(m.cfg[0x17] & 0xC0 == 0 and b'DISKSOUND=OFF\r\n' in cfgtext(), 'default: OFF')
m.press('start', 3, 10)
check('OFF' in row('DISK SOUND'), 'menu: DISK SOUND OFF')
seq = []
for key in ('right', 'right', 'right', 'left'):
    m.press(key, 1, 3)
    seq.append((m.cfg[0x17] >> 6, row('DISK SOUND').split()[-1]))
check(seq == [(1, 'LOW'), (2, 'HIGH'), (0, 'OFF'), (2, 'HIGH')], 'LOW, HIGH, OFF, LEFT: HIGH; CFG2 at once')
low = m.cfg[0x17] & 0x3F
row('PAD MODE'); m.press('right', 1, 3)
row('DISABLE UP'); m.press('right', 1, 3)
row('VIDEO OUT'); m.press('right', 1, 3)
check(m.cfg[0x17] == 0x80 | (low ^ 0x34), 'other CFG2 items keep the drive sound')
n0 = len(m.ctrl_log)
m.press('start', 3, 10)
check(not any(v & 2 for _, v in m.ctrl_log[n0:]), 'no cold start')
check(b'DISKSOUND=HIGH\r\n' in cfgtext(), 'SETUP.CFG: DISKSOUND=HIGH')
m = boot()
check(m.cfg[0x17] == 0x80 | (low ^ 0x34), 'restart: HIGH from SETUP.CFG')
m.press('start', 3, 10); row('DISK SOUND'); m.press('left', 1, 3); m.press('start', 3, 10)
check(b'DISKSOUND=LOW\r\n' in cfgtext(), 'SETUP.CFG: DISKSOUND=LOW')

# ---- longest ROM and directory paths: every setting before the directories is kept ----
m.press('start', 3, 10)
sym = m.symbol
for i in range(3):
    m.ram[0xD00 + 64 * i:0xD00 + 64 * i + 64] = b'/' + b'R' * 62 + b'\0'
    m.ram[0xA00 + 16 * i:0xA00 + 16 * i + 11] = b'LONGNAMEROM'
for i in range(4):
    for base in (0xC00, 0xF00): m.ram[base + 64 * i:base + 64 * i + 64] = b'/' + b'D' * 62 + b'\0'
row('DISK SOUND'); m.press('right', 1, 3)
m.press('start', 3, 10); m.frames(20)
t = cfgtext()
print(len(t), t.find(b'DISKSOUND'), t.rstrip())
check(len(t) == 512 and b'SDCARD=1\r\nDISKSOUND=HIGH\r\n' in t and t.endswith(b'\r\n'), 'long paths: all settings fit into 512 bytes')

print('TEST_A8_DRVSND:', 'PASS' if not fails else f'{fails} FAILED')
sys.exit(1 if fails else 0)
