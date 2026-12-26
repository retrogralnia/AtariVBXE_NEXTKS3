"""Firmware test: menu SD CARD 1/2. SETUP.CFG stays on card 1 (found at power-up); all file
lists (also OS / BASIC) use the card chosen in the menu, each card keeps its directories, ROM
files remember their card (OS=2:/...); the choice
is saved (SDCARD=2) and used again after a restart; missing card 2 -> card 1."""
import os, sys
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from a8model import A8OSD, REAL_FRAME
from sdmodel import make_fat32, SDCard
from fatcheck import Fat

fails = 0
def check(cond, what):
    global fails
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond: fails += 1

def atr(n, fill):
    return bytes([0x96, 0x02, n * 8, 0, 128, 0, 0]) + bytes(9) + bytes([fill]) * (n * 128)

OS = bytes((i * 3 + 1) & 0xFF for i in range(16384))
BAS = bytes((i * 5 + 9) & 0xFF for i in range(8192))
OS2 = bytes((i * 7 + 2) & 0xFF for i in range(16384))
img1 = make_fat32({'ONE.ATR': atr(4, 0x11), 'ROMS/MYOS.ROM': OS, 'ROMS/MYBAS.ROM': BAS}, subdir='ATARI', total_mb=64)
img2 = make_fat32({'TWO.ATR': atr(5, 0x22), 'GAMES/DEEP.ATR': atr(6, 0x33), 'ROMS/OS2.ROM': OS2},
                  subdir='ATARI', total_mb=64)

def boot(i1, i2):
    m = A8OSD(SDCard(i1), sd2=SDCard(i2) if i2 is not None else None)
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
    return m

def cfgtext(img):
    f = Fat(img)
    at = f.find(f.root, b'ATARI      ')
    e = f.find(at[2], b'SETUP   CFG')
    return None if e is None else b''.join(bytes(f.clus(x)) for x in f.chain(e[2]))[:e[3]]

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

def sdline(m):
    for l in m.text().split('\n'):
        if l.strip().upper().startswith('SD CARD'): return l.upper()
    return ''

m = boot(img1, img2)
menu(m)
open_list(m, 1)
check('ONE.ATR' in rows(m) and 'TWO.ATR' not in rows(m), 'default: D1 list from card 1')
m.press('break', 2, 3)
menu_ready(m)
goto(m, 18)
check(sdline(m).split()[-1] == '1', 'menu SD CARD 1')
m.press('right', 1, 3)
check(sdline(m).split()[-1] == '2', 'RIGHT: SD CARD 2')
open_list(m, 1)
check('TWO.ATR' in rows(m) and 'GAMES/' in rows(m) and 'ONE.ATR' not in rows(m), 'D1 list from card 2')
pick(m, 'GAMES/')
m.run_until(lambda: 'DEEP.ATR' in m.text().upper(), limit_frames=3000)
m.frames(10)
pick(m, 'DEEP.ATR')
menu_ready(m)
check(bytes(m.sram[0x300000:0x300000 + 16 + 6 * 128]) == atr(6, 0x33), 'DEEP.ATR from card 2 loaded')
open_list(m, 8, '<BUILT-IN>')             # OS list: card of SD CARD (2)
check('OS2.ROM' in rows(m) and 'MYOS.ROM' not in rows(m), 'OS list from card 2')
pick(m, 'OS2.ROM')
menu_ready(m)
check(bytes(m.sram[0x114000:0x118000]) == OS2, 'OS file from card 2 loaded')
goto(m, 18)
m.press('left', 1, 3)                       # BASIC from card 1
open_list(m, 9, '<BUILT-IN>')
check('MYBAS.ROM' in rows(m), 'SD CARD 1: BASIC list from card 1')
pick(m, 'MYBAS.ROM')
menu_ready(m)
check(bytes(m.sram[0x110000:0x112000]) == BAS, 'BASIC file from card 1 loaded')
goto(m, 18)
m.press('right', 1, 3)
m.press('f12')
m.run_until(lambda: m.ctrl & 0x21 == 0, limit_frames=600)
t1 = cfgtext(img1)
check(t1 is not None and b'SDCARD=2\r\n' in t1 and b'DIRDISK2=/ATARI/GAMES\r\n' in t1
      and b'DIRDISK=/ATARI\r\n' in t1
      and b'OS=2:/ATARI/ROMS/OS2.ROM\r\n' in t1 and b'BASICROM=1:/ATARI/ROMS/MYBAS.ROM\r\n' in t1
      and b'DIRROM2=/ATARI/ROMS\r\n' in t1 and b'DIRROM=/ATARI/ROMS\r\n' in t1,
      'SETUP.CFG on card 1: SDCARD=2, DIRDISK2, OS=2:..., BASICROM=1:..., DIRROM, DIRROM2')
check(cfgtext(img2) is None, 'nothing written to card 2')

m = boot(img1, img2)                         # restart
check(bytes(m.sram[0x114000:0x118000]) == OS2 and bytes(m.sram[0x110000:0x112000]) == BAS,
      'restart: OS from card 2, BASIC from card 1')
menu(m)
goto(m, 18)
check(sdline(m).split()[-1] == '2', 'restart: SD CARD 2')
open_list(m, 1)
check('DEEP.ATR' in rows(m), 'restart: D1 list in card 2:/ATARI/GAMES')
m.press('break', 2, 3)
menu_ready(m)

                                             # each card keeps its directory
goto(m, 18)
m.press('left', 1, 3)
check(sdline(m).split()[-1] == '1', 'back to SD CARD 1')
open_list(m, 1)
check('ONE.ATR' in rows(m), 'card 1: its own directory (/ATARI)')
m.press('break', 2, 3)
menu_ready(m)
goto(m, 18)
m.press('right', 1, 3)
open_list(m, 1)
check('DEEP.ATR' in rows(m) and '../' in rows(m), 'card 2 again: /ATARI/GAMES kept')
m.press('break', 2, 3)
menu_ready(m)

c1 = make_fat32({'ONE.ATR': atr(4, 0x11), 'SUB1/S1.ATR': atr(4, 0x44)}, subdir='ATARI', total_mb=64)
c2 = make_fat32({'TWO.ATR': atr(5, 0x22), 'SUB2/S2.ATR': atr(4, 0x55)}, subdir='ATARI', total_mb=64)
m = boot(c1, c2)
menu(m)
open_list(m, 1)
pick(m, 'SUB1/')
m.run_until(lambda: 'S1.ATR' in m.text().upper(), limit_frames=3000)
m.frames(10)
m.press('break', 2, 3)
menu_ready(m)
goto(m, 18)
m.press('right', 1, 3)
open_list(m, 1)
pick(m, 'SUB2/')
m.run_until(lambda: 'S2.ATR' in m.text().upper(), limit_frames=3000)
m.frames(10)
m.press('break', 2, 3)
menu_ready(m)
m.press('f12')
m.run_until(lambda: m.ctrl & 0x21 == 0, limit_frames=600)
t = cfgtext(c1)
check(b'DIRDISK=/ATARI/SUB1\r\n' in t and b'DIRDISK2=/ATARI/SUB2\r\n' in t, 'SETUP.CFG: DIRDISK (card 1) and DIRDISK2 (card 2)')
m = boot(c1, c2)                             # restart with SD CARD 2
menu(m)
open_list(m, 1)
check('S2.ATR' in rows(m), 'restart: card 2 list in /ATARI/SUB2')
m.press('break', 2, 3)
menu_ready(m)
goto(m, 18)
m.press('left', 1, 3)
open_list(m, 1)
check('S1.ATR' in rows(m), 'restart, SD CARD 1: list in /ATARI/SUB1')
m.press('break', 2, 3)
menu_ready(m)

m = boot(img1, None)                         # card 2 missing: card 1
check(bytes(m.sram[0x114000:0x118000]) != OS2 and bytes(m.sram[0x110000:0x112000]) == BAS,
      'card 2 missing: built-in OS, BASIC from card 1')
menu(m)
open_list(m, 1)
check('ONE.ATR' in rows(m), 'card 2 missing: list from card 1')

class DeadCard:                              # card pulled out: no answer
    cs = False
    def select(self, on): pass
    def xfer(self, v): return 0xFF

i1 = make_fat32({'ONE.ATR': atr(4, 0x11)}, subdir='ATARI', total_mb=64)
i2 = make_fat32({'TWO.ATR': atr(5, 0x22)}, subdir='ATARI', total_mb=64)
m = boot(i1, i2)                             # SETUP.CFG created on card 1
before2 = bytes(i2)
m.sd = DeadCard()                            # card 1 pulled out after power-up
menu(m)
goto(m, 18)
m.press('right', 1, 3)                       # setting changed -> SETUP.CFG when the menu closes
m.press('f12')
m.run_until(lambda: m.ctrl & 0x21 == 0, limit_frames=600)
m.frames(20)
check(bytes(i2) == before2, 'card 1 missing: SETUP.CFG not written to card 2')

class DropCard(SDCard):                      # falls back into the idle state (seen on the KS3)
    dropped = False
    def exec(self, c):
        n = c[0] & 0x3F
        if n == 0: self.dropped = False
        if self.dropped and n == 17:
            self.out = [0xFF, 0x05]; return
        super().exec(c)

i1 = make_fat32({'ONE.ATR': atr(4, 0x11)}, subdir='ATARI', total_mb=64)
i2 = make_fat32({'TWO.ATR': atr(5, 0x22)}, subdir='ATARI', total_mb=64)
d2 = DropCard(i2)
m = A8OSD(SDCard(i1), sd2=d2)
m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
menu(m)
goto(m, 18)
m.press('right', 1, 3)
open_list(m, 1)
d2.dropped = True                            # card resets while the list is shown
pick(m, 'TWO.ATR')
menu_ready(m)
check(bytes(m.sram[0x300000:0x300000 + 16 + 5 * 128]) == atr(5, 0x22) and 'ERROR' not in m.text().upper(),
      'card 2 back in idle state: initialised again, file loaded')

class StuckCard(SDCard):                     # holds MISO low (00 81 seen on the KS3) until clocked out
    stuck = 0
    def xfer(self, b):
        if self.stuck and self.cs:
            self.stuck -= 1
            if self.stuck == 0: self.idle = True; self.out = []; self.cmd = []
            return 0x00
        return super().xfer(b)

i1 = make_fat32({'ONE.ATR': atr(4, 0x11)}, subdir='ATARI', total_mb=64)
i2 = make_fat32({'TWO.ATR': atr(5, 0x22)}, subdir='ATARI', total_mb=64)
d2 = StuckCard(i2)
m = A8OSD(SDCard(i1), sd2=d2)
m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
menu(m)
goto(m, 18)
m.press('right', 1, 3)
open_list(m, 1)
d2.stuck = 1500                              # MISO low for 1500 bytes
pick(m, 'TWO.ATR')
menu_ready(m)
check(bytes(m.sram[0x300000:0x300000 + 16 + 5 * 128]) == atr(5, 0x22) and 'ERROR' not in m.text().upper(),
      'card 2 holding MISO low: clocked out, initialised again, file loaded')

class SlowCard(SDCard):                      # resets by itself, ACMD41 slow to finish afterwards (card 1)
    dropped = False; slow = 0; nev = False
    def exec(self, c):
        n = c[0] & 0x3F
        if n == 0: self.dropped = self.nev; self.a41 = 0
        if self.dropped and n == 17:
            self.out = [0xFF, 0x01]; return
        if n == 41 and self.acmd and (self.nev or self.a41 < self.slow):
            self.acmd = False; self.a41 += 1; self.out = [0xFF, 0x01]; return
        super().exec(c)

def slowtest(slow, nev):
    i1 = make_fat32({'ONE.ATR': atr(4, 0x11)}, subdir='ATARI', total_mb=64)
    d1 = SlowCard(i1)
    m = A8OSD(d1, sd2=None)
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
    menu(m)
    open_list(m, 1)
    d1.dropped = True; d1.slow = slow; d1.nev = nev
    pick(m, 'ONE.ATR')
    if not nev: m.frame_length(REAL_FRAME)   # 6000 tries must fit into the real 3 s timeout
    return m, d1

class HcsCard(SDCard):                       # SDHC after a reset by itself: CMD8 wrong at first, ACMD41 needs HCS
    dropped = False; flaky = False; bad8 = 0
    def exec(self, c):
        n = c[0] & 0x3F
        if n == 0 and self.flaky: self.dropped = False; self.bad8 = 2; self.a41 = 0
        if self.dropped and n == 17:
            self.out = [0xFF, 0x01]; return
        if n == 8 and self.bad8:
            self.bad8 -= 1; self.out = [0xFF, 0x05]; return
        if n == 41 and self.acmd and not (c[1] & 0x40):
            self.acmd = False; self.out = [0xFF, 0x01]; return
        super().exec(c)

i1 = make_fat32({'ONE.ATR': atr(4, 0x11)}, subdir='ATARI', total_mb=64)
d1 = HcsCard(i1)
m = A8OSD(d1, sd2=None)
m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
menu(m)
open_list(m, 1)
d1.dropped = True; d1.flaky = True
pick(m, 'ONE.ATR')
menu_ready(m)
check(bytes(m.sram[0x300000:0x300000 + 16 + 4 * 128]) == atr(4, 0x11) and 'ERROR' not in m.text().upper(),
      'card 1 reset by itself, CMD8 answers 05 twice, ACMD41 needs HCS: file loaded')

m, d1 = slowtest(6000, False)                # more than the old 4096 loop iterations
menu_ready(m)
check(bytes(m.sram[0x300000:0x300000 + 16 + 4 * 128]) == atr(4, 0x11) and 'ERROR' not in m.text().upper(),
      'card 1 reset by itself, slow ACMD41: initialised again, file loaded')

m, d1 = slowtest(0, True)                    # never leaves the idle state
m.run_until(lambda: 'ERROR' in m.text().upper(), limit_frames=6000)
t = m.text().upper().split('\n')
check('READ ERROR' in t[14] and t[12][12:14] == 'OK' and t[13][1:9] == '01 83 01',
      'card 1 never back: error with last good LBA (row 12) and R1 / step / last R1 (row 13)')
check(t[15][1:3] == 'C8' and t[15][4:6] == '01', 'row 15: CMD8 R1 of each init')
print('   ' + t[12] + '\n   ' + t[13] + '\n   ' + t[14] + '\n   ' + t[15])

print('TEST_A8_SD2:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
