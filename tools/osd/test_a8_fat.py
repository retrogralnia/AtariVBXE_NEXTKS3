"""Firmware test: SD card and FAT32 routines in unfavourable situations: creating SETUP.CFG on fragmented, nearly
full and full volumes, several sectors per cluster, FATs that differ, directory slots, power failure after every
sector write, read and write errors, SDSC cards, cards that report the wrong kind of address, long directories, damaged
volumes, and the timing of the board (SPI 17 / 161 CPU cycles per byte).

    python test_a8_fat.py [part of a test name]

SPDX-License-Identifier: GPL-3.0-or-later
"""
import json, os, struct, sys, traceback
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import a8model
from a8model import A8OSD, REAL_FRAME
from sdmodel import make_fat32, SDCard, crc7
from fatcheck import Fat

with open(os.path.join(here, 'osd_a8.sym')) as f: SYM = json.load(f)
with open(os.path.join(here, 'osd_a8.bin'), 'rb') as f: ROM = bytearray(f.read())
# quick start: without the copy of the boot ROM and the clearing of the SRAM (not needed here)
for name in ('copyrom', 'clrram'):
    a = SYM[name]
    p = ROM.index(bytes([0x20, a & 255, a >> 8]), SYM['reset'] - 0x8000, SYM['main'] - 0x8000)
    ROM[p:p + 3] = b'\xEA\xEA\xEA'
ROM = bytes(ROM)

fails = 0
def check(cond, what):
    global fails
    print(('ok   ' if cond else 'FAIL ') + what)
    if not cond: fails += 1

NAME = b'SETUP   CFG'
HEAD = b'; ATARI XE VBXE SETUP'

def atr(n, fill):
    return bytes([0x96, 0x02, n * 8 & 255, n * 8 >> 8, 128, 0, 0]) + bytes(9) + bytes((fill + i * 7 + (i >> 8)) & 255 for i in range(n * 128))

FILES = {'ONE.ATR': atr(4, 0x11), 'DIR/TWO.ATR': atr(30, 0x22), 'THREE.ATR': atr(9, 0x33)}

class Card(SDCard):
    """stop_after = n: power failure, nothing is stored and nothing answers after n sector writes.
    log: ('r'/'w', sector). reject: data response of all writes."""
    stop_after = None
    reject = None
    def __init__(self, img, **k):
        super().__init__(img, **k)
        self.log = []
    def dead(self):
        return self.stop_after is not None and self.writes >= self.stop_after
    def xfer(self, b):
        return 0xFF if self.dead() else super().xfer(b)
    def _read(self, offset):
        self.log.append(('r', offset // 512))
        super()._read(offset)
    def _receive(self, b):
        offset, old = self._block[0], None
        if len(self._block[1]) == 514: old = bytes(self.img[offset:offset + 512])
        w = self.writes
        super()._receive(b)
        if self.writes != w:
            self.log.append(('w', offset // 512))
            if self.reject is not None:
                self.img[offset:offset + 512] = old
                self.out = [self.reject]

def boot(card, card2=None, limit=2500, **k):
    m = A8OSD(card, sd2=card2, rom=ROM, **k)
    m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=limit)
    return m

def var(m, name): return m.ram[SYM[name]]

def setup(img):
    """Entry of SETUP.CFG in /ATARI (or the root) and its contents"""
    f = Fat(img)
    at = f.find(f.root, b'ATARI      ')
    e = f.find(at.cluster if at else f.root, NAME)
    return (e, bytes(f.read(e))) if e else (None, b'')

def tree(img):
    """All files with contents, without SETUP.CFG"""
    f, out = Fat(img), {}
    def walk(c, path):
        for e in f.entries(c):
            if e.attr & 8 or e.name[:1] == b'.' or e.name == NAME: continue
            if e.attr & 16: walk(e.cluster, path + (e.name,))
            else: out[path + (e.name,)] = bytes(f.read(e))
    walk(f.root, ())
    return out

def changed(a, b):
    return [n for n in range(len(a) // 512) if a[n * 512:n * 512 + 512] != b[n * 512:n * 512 + 512]]

def good(before, img, lost_ok=False):
    e, t = setup(img)
    f = Fat(img)
    return (e is not None and e.size == 512 and t.startswith(HEAD) and t.endswith(b'\r\n') and f.chain(e.cluster) == [e.cluster]
            and e.cluster not in Fat(before).allocated() and f.allocated() == Fat(before).allocated() | {e.cluster}
            and f.check(lost_ok) == [] and tree(img) == tree(before))

def fat_set(img, cluster, value, copies=(0, 1)):
    f = Fat(img)
    for k in copies: struct.pack_into('<I', img, f.fat_at + k * f.fat_bytes + 4 * cluster, value)

def fill(img, keep=()):
    """All free clusters in use, except those in keep"""
    f = Fat(img)
    used = f.allocated()
    for c in range(2, f.clusters + 2):
        if c not in used and c not in keep: fat_set(img, c, 0x0FFFFFFF)

def directory(img):
    f = Fat(img)
    return f, f.find(f.root, b'ATARI      ').cluster

# ---- creating SETUP.CFG --------------------------------------------------------------------------------
def test_create():
    for spc in (1, 2, 8, 64):
        for mbr in (True, False):
            for fragment in (True, False):
                img = make_fat32(FILES, total_mb=64, spc=spc, mbr=mbr, fragment=fragment, occupied=130 if spc == 8 else 0)
                before = bytes(img)
                c = Card(img, strict=True)
                m = boot(c)
                f = Fat(img)
                first = [n for k, n in c.log if k == 'w']
                n = [first[0] * 512 >= f.data_at, first[1] * 512 >= f.fat_at + f.fat_bytes, first[2] * 512 >= f.fat_at]
                check(good(before, img, spc == 8) and len(first) == 4 and all(n) and sorted(first) == changed(before, img) and var(m, 'wrlock') == 0,
                      f'create: {spc} sectors per cluster, {"MBR" if mbr else "no MBR"}, {"fragmented" if fragment else "in order"}')

def test_root():
    img = make_fat32({'/A.ATR': atr(2, 1)}, subdir='')
    before = bytes(img)
    boot(Card(img))
    check(good(before, img), 'create: no /ATARI, file in the root directory')

def test_full():
    for spc in (1, 4):
        img = make_fat32(FILES, spc=spc, total_mb=33, fragment=True)
        f = Fat(img)
        last = f.clusters + 1
        check(last % 128 != 127, f'(the FAT has entries behind the last cluster {last})')
        fill(img, {last})
        for k in (0, 1): fat_set(img, last, 0xA0000000, (k,))
        before = bytes(img)
        boot(Card(img))
        e, _ = setup(img)
        raw = struct.unpack_from('<I', img, f.fat_at + 4 * last)[0]
        check(good(before, img, True) and e.cluster == last and raw == 0xAFFFFFFF, f'one free cluster, the last one ({spc} per cluster); upper 4 bits kept')
        img = bytearray(before)
        fill(img)
        before = bytes(img)
        c = Card(img)
        boot(c)
        check(c.writes == 0 and bytes(img) == before, f'volume full ({spc} per cluster): nothing written')

def test_hint():
    for hint, text in ((3000, 'usable'), (0, 'zero'), (0x7FFFFFF0, 'too large'), ('full', 'nothing free behind it')):
        img = make_fat32(FILES, total_mb=33)
        f = Fat(img)
        value = hint
        if hint == 'full':
            value = f.clusters - 300
            for c in range(value, f.clusters + 2): fat_set(img, c, 0x0FFFFFFF)
        struct.pack_into('<I', img, f.start + 512 + 492, value)
        before = bytes(img)
        boot(Card(img))
        e, _ = setup(img)
        check(good(before, img, True) and (e.cluster == 3000) == (hint == 3000), f'FSINFO hint {text}')

def test_fats_differ():
    img = make_fat32(FILES, fragment=True)
    free = max(Fat(img).allocated()) + 1
    fat_set(img, free + 1, 0x0FFFFFFF, (1,))
    before = bytes(img)
    c = Card(img)
    m = boot(c)
    check(c.writes == 0 and bytes(img) == before and var(m, 'wrlock') == 1, 'FATs differ: nothing written')

def test_fat_count():
    img = make_fat32(FILES, fragment=True)          # first FAT declared as reserved: a volume with one FAT
    f = Fat(img)
    img[f.start + 16] = 1
    struct.pack_into('<H', img, f.start + 14, 32 + f.fat_bytes // 512)
    before = bytes(img)
    boot(Card(img))
    check(good(before, img), 'volume with one FAT')
    img = make_fat32(FILES, fragment=True)          # mirroring off, second FAT active, first one useless
    struct.pack_into('<H', img, f.start + 40, 0x81)
    img[f.fat_at:f.fat_at + 512] = b'\xF8\xFF\xFF\x0F' + bytes(508)
    before = bytes(img)
    c = Card(img)
    m = boot(c)
    load(m, 'THREE.ATR', FILES['THREE.ATR'], 'FATs not mirrored: the active FAT is used')
    check(bytes(img) == before, 'FATs not mirrored: nothing written')

# ---- directory slots -----------------------------------------------------------------------------------
def slots(img, spc, used, deleted=None, rest=0):
    """Directory /ATARI (one cluster) with `used` entries, a deleted one, the rest filled with `rest`"""
    f, at = directory(img)
    base = f.data_at + (at - 2) * f.cluster_bytes
    n = f.cluster_bytes // 32
    table = [bytes(img[base + i * 32:base + i * 32 + 32]) for i in range(2)]
    for i in range(2, n):
        if i < used: table.append(b'F%07dTXT' % i + b'\x20' + bytes(20))
        else: table.append(bytes(32) if i == used else bytes([rest]) * 32)
    if deleted is not None: table[deleted] = b'\xE5' + table[deleted][1:]
    img[base:base + f.cluster_bytes] = b''.join(table[:n])
    return base

def test_slots():
    for spc, used, deleted, rest, slot, text in (
            (1, 5, None, 0, 5, 'end of the directory'),
            (1, 9, 4, 0, 4, 'deleted entry used'),
            (1, 16, None, 0, None, 'full: nothing written'),
            (1, 16, 15, 0, 15, 'full with a deleted entry at the end'),
            (1, 15, None, 0, 15, 'last entry of the only cluster'),
            (2, 15, None, 0, 15, 'last entry of a sector, next sector unused'),
            (2, 15, None, 0x41, None, 'last entry of a sector, garbage behind it: nothing written'),
            (2, 16, None, 0, 16, 'first entry of the second sector'),
            (2, 20, None, 0x41, 20, 'garbage behind the end mark stays invisible')):
        img = make_fat32({'X.TXT': b''}, spc=spc, total_mb=40)
        base = slots(img, spc, used, deleted, rest)
        before = bytes(img)
        names = [e.name for e in Fat(img).entries(directory(img)[1])]
        c = Card(img)
        boot(c)
        if slot is None:
            check(c.writes == 0 and bytes(img) == before, 'directory: ' + text)
        else:
            now = [e.name for e in Fat(img).entries(directory(img)[1])]
            check(setup(img)[0] is not None and setup(img)[0].offset == base + slot * 32 and sorted(now) == sorted(names + [NAME])
                  and good(before, img), 'directory: ' + text)
    img = make_fat32({'X.TXT': b''}, total_mb=40)       # a directory with this name
    base = slots(img, 1, 5)
    img[base + 96:base + 108] = NAME + b'\x10'
    before = bytes(img)
    c = Card(img)
    boot(c)
    check(c.writes == 0 and bytes(img) == before, 'directory with the name SETUP.CFG: nothing written')
    img = make_fat32({f'F{i}.TXT': b'' for i in range(12)}, total_mb=40, fragment=True)
    before = bytes(img)                                 # 2 dots, deleted entry, 12 files: slot 15 is the end mark
    boot(Card(img))
    check(good(before, img), 'directory: deleted entry between other entries')

# ---- power failure ------------------------------------------------------------------------------------
def test_power_create():
    for spc in (1, 8):
        for n in range(5):
            img = make_fat32(FILES, spc=spc, fragment=True)
            before = bytes(img)
            c = Card(img)
            c.stop_after = n
            m = boot(c, limit=6000)
            problems = Fat(img).check(lost_ok=True)
            # between the two FAT writes only the copy is new; the first FAT still says "free"
            fine = problems == (['the FATs differ'] if n == 2 else [])
            e, t = setup(img)
            check(fine and tree(img) == tree(before) and (e is None if n < 4 else good(before, img)) and c.writes == n,
                  f'power failure after write {n} ({spc} per cluster): volume valid, files unchanged {problems or ""}')
            c = Card(img)
            boot(c)
            e, t = setup(img)
            check(e is not None and e.size == 512 and t.startswith(HEAD) and Fat(img).check(lost_ok=True) == [] and tree(img) == tree(before),
                  f'... next start: SETUP.CFG in order, FATs equal')

def change(m):
    """SCANLINES changed, menu closed: SETUP.CFG is written"""
    m.press('f12', 3, 5)
    for _ in range(40):
        if var(m, 'sel') == 14: break
        m.press('down', 1, 2)
    m.press('right', 1, 3)
    m.press('f12', 3, 5)
    m.run_until(lambda: not m.ctrl & 1, limit_frames=3000)
    m.frames(5)

def test_power_save():
    for n in range(3):
        img = make_fat32(dict(FILES, **{'SETUP.CFG': b'SPEED=4\r\n'}), fragment=True, spc=2)
        before = bytes(img)
        c = Card(img)
        m = boot(c)
        c.stop_after = n
        change(m)
        e, t = setup(img)
        check(Fat(img).check() == [] and tree(img) == tree(before) and e.size == (512 if n == 2 else 9) and c.writes == n
              and (t == b'SPEED=4\r\n' if n == 0 else t[:9] == HEAD[:9]), f'short SETUP.CFG, power failure after write {n}: volume valid')

# ---- errors ---------------------------------------------------------------------------------------------
def test_read_errors():
    img = make_fat32(FILES, fragment=True)
    c = Card(bytearray(img))
    boot(c)
    kinds = ''.join(k for k, _ in c.log)
    check(kinds.count('w') == 4 and 'w' in kinds, f'(sector accesses of a start: {kinds})')
    bad = []
    for number in range(1, kinds.count('r') + 1):
        now = bytearray(img)
        c = Card(now)
        c.corrupt = {number}
        m = boot(c, limit=6000)
        seen = 0
        for k, _ in c.log:
            if k == 'r': seen += 1
            elif seen >= number: bad.append(number)
        reads_before_write = kinds.index('w')
        if number <= reads_before_write and bytes(now) != bytes(img): bad.append(number)
        if tree(now) != tree(img) or [p for p in Fat(now).check(True) if p != 'the FATs differ']: bad.append(-number)
        if var(m, 'wrlock') != 1: bad.append(1000 + number)
    check(not bad, f'bit error in any one of the {kinds.count("r")} reads: no write afterwards {bad or ""}')

def test_write_errors():
    for answer in (0xEB, 0xED, 0xFF):                   # CRC error, write error, no answer
        img = make_fat32(FILES)
        before = bytes(img)
        c = Card(img)
        c.reject = answer
        m = boot(c, limit=6000)
        check(c.writes == 1 and bytes(img) == before and var(m, 'wrlock') == 1, f'data response {answer:02X}: no second write')
    class Liar(Card):                                   # says "accepted", stores something else
        def _receive(self, b):
            block, w = self._block[0], self.writes
            super()._receive(b)
            if self.writes != w: self.img[block + 100] ^= 1
    img = make_fat32(FILES)
    c = Liar(img)
    m = boot(c, limit=6000)
    check(c.writes == 1 and var(m, 'wrlock') == 1 and Fat(img).check() == [], 'wrong data on the card after writing: noticed, no second write')

def test_bad_volume():
    img = make_fat32(dict(FILES, **{'SETUP.CFG': b'SPEED=4\r\n' * 80}))
    e, _ = setup(img)
    for cluster in (0, 1, Fat(img).clusters + 2, 0x0FFFFFF7):
        now = bytearray(img)
        struct.pack_into('<H', now, e.offset + 20, cluster >> 16)
        struct.pack_into('<H', now, e.offset + 26, cluster & 0xFFFF)
        before = bytes(now)
        c = Card(now)
        m = boot(c)
        change(m)
        check(c.writes == 0 and bytes(now) == before, f'SETUP.CFG with cluster {cluster:X}: nothing written')
    now = make_fat32(FILES)                             # directory chain that never ends
    f, at = directory(now)
    fat_set(now, at, at)
    base = f.data_at + (at - 2) * 512
    now[base:base + 512] = (b'NOTHING TXT\x20' + bytes(20)) * 16
    before = bytes(now)
    c = Card(now)
    m = boot(c, limit=30000)
    check(c.writes == 0 and bytes(now) == before and var(m, 'wrlock') == 1, 'endless directory chain: noticed, nothing written')
    for text, change_it in (('no signature', lambda i, s: i.__setitem__(510, 0)),
                            ('no FAT32 partition', lambda i, s: i.__setitem__(slice(s, s + 512), bytes(512))),
                            ('4096-byte sectors', lambda i, s: i.__setitem__(s + 12, 16)),
                            ('3 sectors per cluster', lambda i, s: i.__setitem__(s + 13, 3)),
                            ('root cluster 0', lambda i, s: i.__setitem__(s + 44, 0))):
        now = make_fat32(FILES)
        change_it(now, Fat(now).start)
        before = bytes(now)
        c = Card(now)
        m = boot(c, limit=6000)
        want = {'no signature': 3, 'no FAT32 partition': 4}.get(text, 5)
        check(c.writes == 0 and bytes(now) == before and var(m, 'errc') == want and var(m, 'wrlock') == 1 and var(m, 'sdok') == 0,
              f'{text}: error {var(m, "errc")}, writing locked')

def test_partitions():
    img = make_fat32(FILES)
    entry = bytes(img[446:462])
    img[446:510] = (bytes([0x80, 0, 0, 0, 0x83, 0, 0, 0]) + struct.pack('<II', 1, 100) + bytes(16)
                    + entry[:4] + b'\x0B' + entry[5:] + bytes(16))
    before = bytes(img)
    boot(Card(img))
    img[446:462] = entry                                # fatcheck looks at the first partition
    check(setup(img)[0] is not None and tree(img) == tree(before[:446] + entry + before[462:]), 'FAT32 in the third partition')

# ---- kinds of cards ---------------------------------------------------------------------------------------
class WrongCcs(Card):
    def exec(self, c):
        super().exec(c)
        if c[0] == 0x7A and not self.idle: self.out[-4] ^= 0x40

def load(m, name, data, text):
    m.press('f12', 3, 8)
    m.press('enter', 2, 3)
    m.run_until(lambda: 'EJECT' in m.text().upper(), limit_frames=6000)
    m.frames(4)
    for _ in range(40):
        lines = [l for l in m.text().split('\n')[2:15] if any(ch.islower() for ch in l)]
        if lines and lines[0].strip().upper() == name: break
        m.press('down', 1, 3)
    m.press('enter', 2, 1)
    m.run_until(lambda: 'SCANLINES' in m.text().upper() or 'ERROR' in m.text().upper(), limit_frames=20000)
    check(bytes(m.sram[0x300000:0x300000 + len(data)]) == data, text)
    m.press('f12', 3, 5)
    m.run_until(lambda: not m.ctrl & 1, limit_frames=3000)

def test_cards():
    big = atr(300, 0x44)
    for text, cls, options in (('SDHC, slow answers', Card, dict(ncr=8, token_delay=60, busy=400)),
                               ('SDSC', Card, dict(sdhc=False)),
                               ('SDSC version 1', Card, dict(sdhc=False, v2=False)),
                               ('SDSC that claims block addresses', WrongCcs, dict(sdhc=False)),
                               ('SDHC that claims byte addresses', WrongCcs, dict(sdhc=True))):
        for mbr in (True, False):
            img = make_fat32(dict(FILES, **{'BIG.ATR': big}), fragment=True, mbr=mbr)
            before = bytes(img)
            c = cls(img, strict=True, **options)
            m = boot(c)
            check(good(before, img) and var(m, 'wrlock') == 0, f'{text}, {"MBR" if mbr else "no MBR"}: SETUP.CFG created')
            load(m, 'BIG.ATR', big, '... file loaded')
            check(m.ram[SYM['adrfix']] == (0 if cls is Card else 1 if options['sdhc'] else 2), '... kind of address remembered')
            w = c.writes
            c.idle = True                               # card falls back into the idle state
            m.sram[0x300000:0x310000] = bytes(0x10000)
            load(m, 'BIG.ATR', big, '... loaded again after a reset of the card')
            check(c.writes == w, '... nothing written meanwhile')

def test_long_root():
    files = {f'/F{i:03}.ATR|Long file name number {i:03}.atr': atr(1, i) for i in range(100)}
    files.update({'/HIDE.TXT': b'x', 'A.ATR': atr(1, 1)})
    img = make_fat32(files, subdir='ATARI', fragment=True, total_mb=40)
    # /ATARI is the first entry: move it behind the files, into the last cluster of the root directory
    f = Fat(img)
    chain = f.chain(f.root)
    a = f.find(f.root, b'ATARI      ')
    raw = bytes(img[a.offset:a.offset + 32])
    img[a.offset] = 0xE5
    places = [f.data_at + (c - 2) * 512 + i for c in chain for i in range(0, 512, 32)]
    end = places.index(f.entries(f.root)[-1].offset) + 1
    img[places[end]:places[end] + 32] = raw
    before = bytes(img)
    m = boot(Card(img))
    check(len(chain) > 20 and good(before, img), f'root directory with {len(chain)} clusters: /ATARI found in cluster {end // 16 + 1}')
    img = make_fat32({k: v for k, v in files.items() if k[0] == '/'}, subdir='', fragment=True, total_mb=40)
    m = boot(Card(img))
    m.press('f12', 3, 8)
    m.press('enter', 2, 3)
    m.run_until(lambda: 'EJECT' in m.text().upper(), limit_frames=6000)
    names = [bytes(m.ram[SYM['LFNTAB'] + 32 * k:SYM['LFNTAB'] + 32 * k + 32]).split(b'\0')[0].decode() for k in m.ram[SYM['IDX']:SYM['IDX'] + var(m, 'nfiles')]]
    check(names == ['<EJECT>'] + [f'Long file name number {i:03}.atr'[:30] for i in range(100)], 'all 100 long names, sorted')
    img = make_fat32({f'/G{i:03}.ATR': b'' for i in range(300)}, subdir='', total_mb=40)
    m = boot(Card(img))
    m.press('f12', 3, 8)
    m.press('enter', 2, 3)
    m.run_until(lambda: 'EJECT' in m.text().upper(), limit_frames=9000)
    check(var(m, 'nfiles') == SYM['MAXF'], '300 files: the table stops at 240 entries')

def test_errors_in_file():
    data = atr(150, 0x66)                               # 38 sectors, most of them copied while the next one is read
    sectors = (len(data) + 511) // 512
    for fail in ('bit error', 'reset'):
        for at in (1, 2, 3, 9, sectors - 1, sectors):
            class Drop(Card):
                gone, target = False, 0
                def exec(self, c):
                    if c[0] == 0x40: self.gone = False
                    if c[0] == 0x51 and self.reads == self.target - 1 and self.target:
                        self.target, self.gone = 0, True
                    if self.gone and c[0] != 0x40: self.idle = True
                    super().exec(c)
            img = make_fat32({'BIG.ATR': data, 'SETUP.CFG': HEAD + b'\r\n' + bytes(600)}, fragment=False, spc=8)
            c = Drop(img)
            m = boot(c)
            start = Fat(img).path('/ATARI/BIG.ATR').cluster
            first = (Fat(img).data_at + (start - 2) * 4096) // 512
            n = [0]
            read = c._read
            def _read(offset):
                if offset // 512 == first and not n[0]:
                    n[0] = c.reads + 1
                    if fail == 'bit error': c.corrupt = {n[0] + at - 1}
                    elif at > 1: c.target = n[0] + at - 1
                read(offset)
            c._read = _read
            load(m, 'BIG.ATR', data, f'{fail} at sector {at} of {sectors}: read again, file right in the SRAM')
            check(bytes(m.sram[0x300000 + len(data):0x300000 + len(data) + 64]) == b'\xAA' * 64, '... and nothing behind it')
            check(var(m, 'wrlock') == (0 if fail == 'reset' and at == 1 else 1), '... writing locked')

def test_input():
    m = boot(Card(make_fat32(FILES)))
    m.press('f12', 3, 5)
    pos = var(m, 'sel')
    for key, step in (('DOWN', 1), ('6', 1), ('A', 1), ('joy down', 1), ('down', 1), ('UP', -1), ('7', -1), ('Q', -1),
                      ('joy up', -1), ('up', -1)):
        m.press(key, 2, 2)
        pos += step
        check(var(m, 'sel') == pos, f'key {key}')
    for _ in range(12): m.press('DOWN', 2, 2)           # item 13: CPU speed
    for key, value in (('8', 2), ('RIGHT', 4), ('joy right', 8), ('right', 16), ('5', 8), ('LEFT', 4), ('joy left', 2), ('left', 1)):
        m.press(key, 2, 2)
        check(m.cfg[0x14] == value, f'key {key}')
    pos = var(m, 'sel')
    def hold(key, frames):                              # with the frame length of the board: drawing takes no frame
        m.frame_length(REAL_FRAME)
        m.run(REAL_FRAME)
        m._input(key, True)
        m.run(frames * REAL_FRAME)
        m._input(key, False)
        m.run(2 * REAL_FRAME)
        m.frame_length(a8model.FRAME)
    hold('up', 17)
    check(var(m, 'sel') == pos - 1, 'direction held for 17 frames: one step')
    hold('up', 28)
    check(var(m, 'sel') == pos - 5, 'direction held for 28 frames: repeated after 18 and then every 4 frames')
    for key in ('BREAK', 'EDIT', ('CAPS', 'SPACE'), 'esc', 'drive', 'start', 'f12'):
        if not m.ctrl & 1: m.press('f12', 3, 5)
        opened = m.ctrl & 1
        m.press(key, 3, 8)
        m.run_until(lambda: not m.ctrl & 1, limit_frames=300)
        check(opened and m.ctrl & 0x21 == 0, f'{key} closes the menu')
    m.press('f12', 3, 5)
    while var(m, 'sel') != 19: m.press('down', 1, 2)
    m.press('ENTER', 2, 2)
    m.press('up', 2, 2)
    m.press('down', 2, 2)
    m.press('fire', 2, 2)
    check('ENTER AGAIN' in m.text().upper() and not m.ctrl & 8, 'EXIT TO NEXT: another key in between, asks again')
    m.press('fire', 2, 2)
    check(m.ctrl & 8, 'ENTER twice: back to the Next')

# ---- timing -------------------------------------------------------------------------------------------------
def test_speed():
    data = atr(2000, 0x5A)
    save = dict(A8OSD.SPI_CYC)
    try:
        for text, cycles in (('model', save), ('board', dict(A8OSD.SPI_REAL))):
            A8OSD.SPI_CYC = cycles
            img = make_fat32({'BIG.ATR': data}, fragment=False, spc=8)
            before = bytes(img)
            c = Card(img, strict=True)
            m = boot(c)
            check(good(before, img), f'{text} timing: SETUP.CFG created')
            times = []
            read = c._read
            c._read = lambda offset: (times.append(m.cyc), read(offset))
            load(m, 'BIG.ATR', data, f'{text} timing: file loaded')
            steps = sorted(b - a for a, b in zip(times[-400:], times[-399:]))
            n = steps[len(steps) // 2]
            print(f'     {text}: {n} CPU cycles per sector ({n / 512:.1f} per byte, {7089844 / n / 2:.0f} KB/s)')
            check(n < 20000, f'{text} timing: fewer than 20000 cycles per sector')
    finally:
        A8OSD.SPI_CYC = save

if __name__ == '__main__':
    for name, test in list(globals().items()):
        if name.startswith('test_') and (len(sys.argv) < 2 or sys.argv[1] in name):
            print(f'---- {name}')
            try: test()
            except Exception: traceback.print_exc(file=sys.stdout); check(False, name)
    print('TEST_A8_FAT:', 'PASS' if fails == 0 else f'FAIL ({fails})')
    sys.exit(1 if fails else 0)
