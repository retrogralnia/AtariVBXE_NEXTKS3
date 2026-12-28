"""Firmware test: the ROM files are remembered with their directory in SETUP.CFG
(OS=/ATARI/ROMS/MORE/ATARIO~1.ROM), loaded from there after a restart, the built-in
(Altirra) ROM only if the file is gone; the menu shows the long file name."""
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

OS = bytes((i * 7 + 3) & 0xFF for i in range(16384))
BAS = bytes((i * 5 + 1) & 0xFF for i in range(8192))
LOS = 'Atari OS v3 85.01.03.rom'
LBAS = 'Atari Basic vC.rom'

def boot(img):
    m = A8OSD(SDCard(img))
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
    return m

def cfgtext(img):
    f = Fat(img)
    at = f.find(f.root, b'ATARI      ')
    e = f.find(at[2], b'SETUP   CFG')
    return b''.join(bytes(f.clus(x)) for x in f.chain(e[2]))[:e[3]]

def menu(m):
    m.press('f12')
    m.run_until(lambda: 'PAD MODE' in m.text().upper(), limit_frames=3000)
    m.frames(3)

def menu_ready(m):
    m.run_until(lambda: 'PAD MODE' in m.text().upper() and m.ctrl & 1, limit_frames=3000)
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

def pick(m, name):
    r = rows(m)
    i = [k for k, x in enumerate(r) if x.startswith(name)][0]
    cur = r.index(sel_text(m))
    for _ in range(abs(i - cur)): m.press('down' if i > cur else 'up', 1, 1)
    m.press('enter', 2, 2)

def open_list(m, item, marker):
    goto(m, item)
    m.press('enter', 2, 3)
    m.run_until(lambda: marker in m.text().upper(), limit_frames=3000)
    m.frames(10)

def line_of(m, label):
    for l in m.text().split('\n'):
        if l.strip().upper().startswith(label): return l.upper()
    return ''

img = make_fat32({'ROMS/MORE/ATARIO~1.ROM|' + LOS: OS, 'ATARIB~1.ROM|' + LBAS: BAS,
                  'X.ATR': bytes(16)}, subdir='ATARI', total_mb=64)
m = boot(img)
menu(m)
open_list(m, 14, '<BUILT-IN>')                      # OS: /ATARI/ROMS
pick(m, 'MORE/')
m.run_until(lambda: 'ATARI OS V3' in m.text().upper(), limit_frames=3000)
m.frames(10)
pick(m, 'ATARI OS V3')
menu_ready(m)
check(bytes(m.sram[0x114000:0x118000]) == OS, 'OS file loaded into the XL OS slot')
goto(m, 15)
print(line_of(m, 'OS'))
check('ATARI OS V3 85.01.03' in m.text().upper(), 'menu: long name of the OS file (20 characters)')
open_list(m, 15, '<BUILT-IN>')                      # BASIC: list starts in ROMS/MORE (remembered)
pick(m, '../')
m.run_until(lambda: 'MORE/' in m.text().upper(), limit_frames=3000)
m.frames(10)
pick(m, '../')
m.run_until(lambda: 'ATARI BASIC' in m.text().upper(), limit_frames=3000)
m.frames(10)
pick(m, 'ATARI BASIC')
menu_ready(m)
check(bytes(m.sram[0x110000:0x112000]) == BAS, 'BASIC file loaded')
check('ATARI BASIC VC' in line_of(m, 'BASIC'), 'menu: long name of the BASIC file (after ON/OFF)')
m.press('f12')
m.run_until(lambda: m.ctrl & 0x21 == 0, limit_frames=600)
txt = cfgtext(img)
print(txt.rstrip().decode())
check(b'OS=1:/ATARI/ROMS/MORE/ATARIO~1.ROM\r\n' in txt, 'SETUP.CFG: OS with its directory')
check(b'BASICROM=1:/ATARI/ATARIB~1.ROM\r\n' in txt, 'SETUP.CFG: BASIC with its directory')
check(txt.endswith(b'\r\n') and len(txt) == 512, 'SETUP.CFG: one sector, CR LF at the end')

# restart: same files again (not in /ATARI/ROMS), long names in the menu
m = boot(img)
check(bytes(m.sram[0x114000:0x118000]) == OS, 'restart: OS file from /ATARI/ROMS/MORE')
check(bytes(m.sram[0x110000:0x112000]) == BAS, 'restart: BASIC file from /ATARI')
menu(m)
goto(m, 15)
check('ATARI OS V3 85.01.03' in m.text().upper() and 'ATARI BASIC VC' in line_of(m, 'BASIC'),
      'restart: menu shows the long names')

# file gone: built-in ROM (Altirra)
img2 = make_fat32({'SETUP.CFG': b'OS=/ATARI/ROMS/MORE/GONE.ROM\nBASICROM=/ATARI/ATARIB~1.ROM\n',
                   'ATARIB~1.ROM|' + LBAS: BAS}, subdir='ATARI', total_mb=64)
m = boot(img2)
check(bytes(m.sram[0x114000:0x118000]) != OS and bytes(m.sram[0x110000:0x112000]) == BAS,
      'missing OS file: built-in OS, BASIC file still loaded')
menu(m)
goto(m, 15)
check('ALTIRRA' in line_of(m, 'OS'), 'menu: OS ALTIRRA')

# old SETUP.CFG without a directory: /ATARI/ROMS, then /ATARI (as before)
img3 = make_fat32({'SETUP.CFG': b'OS=ATARIO~1.ROM\n', 'ROMS/ATARIO~1.ROM|' + LOS: OS},
                  subdir='ATARI', total_mb=64)
m = boot(img3)
check(bytes(m.sram[0x114000:0x118000]) == OS, 'old entry without directory: found in /ATARI/ROMS')
menu(m)
goto(m, 15)
check('ATARI OS V3 85.01.03' in m.text().upper(), 'old entry: long name shown')

print('TEST_A8_ROMCFG:', 'PASS' if fails == 0 else f'FAIL ({fails})')
sys.exit(1 if fails else 0)
