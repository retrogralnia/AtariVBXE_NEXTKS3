"""Firmware test: images of more than 768K (up to 2 MB) in D1. They lie at $200000 over the cartridge, all disk slots
and the tape; whatever comes later into one of these areas ejects the image. The cases run in parallel."""
import os, sys, random
from concurrent.futures import ProcessPoolExecutor
here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
from a8model import A8OSD, SioHandler
from sdmodel import make_fat32, SDCard

def atr(total, dd, seed):
    """ATR file of total bytes"""
    n = (total - 16) // 16
    return bytes([0x96, 2, n & 255, n >> 8 & 255, 0 if dd else 128, 1 if dd else 0, n >> 16]) + bytes(9) \
        + random.Random(seed).randbytes(total - 16)

class Session:
    def __init__(self, name, files):
        self.name, self.log, self.fails = name, [], 0
        self.m = m = A8OSD(SDCard(make_fat32(files, subdir='ATARI', total_mb=64)))
        m.run_until(lambda: any(not (v & 2) for _, v in m.ctrl_log), limit_frames=900)
        self.menu()

    def check(self, cond, what):
        self.log.append(('ok   ' if cond else 'FAIL ') + f'{self.name}: {what}')
        self.fails += not cond

    def menu(self):
        m = self.m
        if not m.ctrl & 1: m.press('f12', 3, 5)
        m.run_until(lambda: m.ctrl & 1 and 'PAD MODE' in m.text().upper(), limit_frames=3000)
        m.frames(3)

    def goto(self, item):
        m = self.m
        while (d := item - m.ram[m.symbol('sel')]): m.press('down' if d > 0 else 'up', 1, 1)
        m.frames(3)

    def row(self, item):
        self.menu(); self.goto(item)
        return next(l for l in self.m.text().split('\n')[1:] if any(c.islower() for c in l)).upper()

    def load(self, item, name, boot_key=None):
        """'ok', 'closed' (menu closed) or the message"""
        m = self.m
        self.menu(); self.goto(item)
        m.press('enter', 2, 3)
        m.run_until(lambda: '<EJECT>' in m.text().upper(), limit_frames=3000)
        m.frames(10)
        lines = m.text().split('\n')[2:15]
        cursor = next(i for i, l in enumerate(lines) if any(c.islower() for c in l))
        steps = [l.strip().upper() for l in lines].index(name) - cursor
        for _ in range(abs(steps)): m.press('down' if steps > 0 else 'up', 1, 1)
        m.press('enter', 2, 2)
        def end():
            t = m.text().upper()
            return 'TOO LARGE' in t or not m.ctrl & 1 or 'BREAK' in t and boot_key or 'PAD MODE' in t and 'LOADING' not in t
        m.run_until(end, limit_frames=200000)
        m.frames(5)
        if 'TOO LARGE' in m.text().upper():
            m.press('enter', 2, 5); m.frames(5)
            return 'too large'
        if boot_key: m.press(boot_key, 2, 5)
        return 'ok' if m.ctrl & 1 else 'closed'

    def close(self):
        m = self.m
        n0 = len(m.ctrl_log)
        if m.ctrl & 1: m.press('f12', 3, 5)
        m.run_until(lambda: not m.ctrl & 0x23, limit_frames=2000)
        m.frames(5)
        return any(v & 2 for _, v in m.ctrl_log[n0:])          # cold start?

    def sio(self, cmd, aux, n, data=None, dev=0):
        m = self.m
        m.sio.got = []
        m.sio.command(0x31 + dev, cmd, aux & 255, aux >> 8)
        if data is not None:
            m.run_until(lambda: len(m.sio.got) >= 1, limit_frames=50, step=50)
            m.sio.data(data)
        m.run_until(lambda: len(m.sio.got) >= n, limit_frames=60, step=100)
        m.run(6000)
        return bytes(m.sio.got)

    def sector(self, n, size):
        g = self.sio(0x52, n, size + 3)
        return g[2:-1] if len(g) == size + 3 and g[:2] == b'AC' and SioHandler.cksum(g[2:-1]) == g[-1] else g

    def loaded(self, d): return self.m.ram[0x400 + 16 * d] & 1

    def verify(self, img, dd):
        """content, sectors at the ends and across $300000 and $3C0000, write, PERCOM"""
        m = self.m
        self.check(bytes(m.sram[0x200000:0x200000 + len(img)]) == img, f'{len(img)} bytes in the SRAM')
        count = (len(img) - 16 - 384) // 256 + 3 if dd else (len(img) - 16) // 128
        self.check(m.ram[0x402] | m.ram[0x403] << 8 == count, f'{count} sectors')
        def place(n): return (16 + 128 * (n - 1), 128) if not dd or n < 4 else (400 + 256 * (n - 4), 256)
        def at(offset): return (offset - 400) // 256 + 4 if dd else (offset - 16) // 128 + 1
        self.close()
        for n in (1, 3, 4, at(0x100000 - 1), at(0x100000 + 300), at(0x1C0000 - 1), at(0x1C0000 + 300), count):
            if n > count: continue
            a, size = place(n)
            self.check(self.sector(n, size) == img[a:a + size], f'sector {n} at {0x200000 + a:06X}')
        self.check(self.sio(0x52, count + 1, 2) == b'AE' and self.sio(0x52, 0, 2) == b'AE', 'sector behind the end, sector 0: E')
        a, size = place(count)
        new = bytes(255 - b for b in img[a:a + size])
        got = self.sio(0x57, count, 3, new)
        self.check(got == b'AAC' and self.sector(count, size) == new, f'sector {count} written and read')
        self.check(bytes(m.sram[0x200000:0x200000 + a]) == img[:a], 'nothing else changed')
        g = self.sio(0x4E, 0, 15)
        self.check(len(g) == 15 and g[0:2] == b'AC' and g[2] == 40 and (g[4] << 8 | g[5]) == count // 40 and (g[8] << 8 | g[9]) == size
                   and SioHandler.cksum(g[2:14]) == g[14], f'PERCOM: {g[4] << 8 | g[5]} sectors per track')

SMALL = atr(92176, False, 1)
CART = b'CART' + bytes([0, 0, 0, 1]) + bytes(8) + random.Random(2).randbytes(8192)
CAS = b'FUJI' + bytes(4) + b'baud' + bytes([0, 0, 0x58, 2]) + b'data' + bytes([128, 0, 0, 1]) + bytes(128)

def case_sd():
    big = atr(1843216, False, 3)                            # 1.8 MB
    s = Session('1.8 MB, 128', {'BIG.ATR': big, 'SMALL.ATR': SMALL, 'CART.CAR': CART, 'TAPE.CAS': CAS})
    s.check(s.load(2, 'SMALL.ATR') == 'ok' and s.loaded(1), 'small disk in D2')
    s.check(s.load(6, 'TAPE.CAS', 'esc') == 'ok' and 'TAPE' in s.row(6), 'cassette inserted')
    s.check(s.load(5, 'CART.CAR') == 'closed' and 'CART' in s.row(5).split()[1], 'cartridge inserted')
    s.check(s.load(1, 'BIG.ATR') == 'ok', 'image accepted in D1')
    s.check(s.loaded(0) and not any(s.loaded(d) for d in (1, 2, 3)), 'D1 loaded, D2-D4 empty')
    s.check(s.row(5).split()[1] == '-' and s.row(6).split()[1] == '-', 'cartridge and cassette ejected')
    s.check(s.close() and s.m.cfg[0x15] == 0, 'menu closed: cartridge off, cold start')
    s.verify(big, False)
    s.check(s.load(2, 'SMALL.ATR') == 'ok' and s.loaded(1) and not s.loaded(0), 'disk into D2: big image ejected')
    s.check(s.load(1, 'SMALL.ATR') == 'ok' and s.loaded(0) and s.loaded(1), 'small disk into D1: D2 stays')
    s.close()
    s.check(s.sector(1, 128) == SMALL[16:144] and s.sector(720, 128) == SMALL[16 + 719 * 128:], 'small disk in D1 is read from its own slot')
    return s

def case_dd():
    big = atr(1843600, True, 4)
    s = Session('1.8 MB, 256', {'BIG.ATR': big, 'CART.CAR': CART, 'SMALL.ATR': SMALL})
    s.check(s.load(1, 'BIG.ATR') == 'ok' and s.loaded(0), 'image accepted in D1')
    s.check(not s.close(), 'no cartridge before: no cold start')
    s.verify(big, True)
    s.check(s.load(5, 'CART.CAR') == 'closed' and not s.loaded(0) and s.m.cfg[0x15] != 0, 'cartridge: big image ejected')
    s.check(bytes(s.m.sram[0x200000:0x202000]) == CART[16:], 'cartridge in the SRAM')
    s.check(s.load(1, 'SMALL.ATR') == 'ok' and s.m.cfg[0x15] != 0, 'small disk: cartridge stays')
    return s

def case_2mb():
    big = atr(2 << 20, False, 5)
    s = Session('2 MB', {'BIG.ATR': big, 'OVER.ATR': atr((2 << 20) + 1, False, 6), 'TAPE.CAS': CAS})
    s.check(s.load(1, 'OVER.ATR') == 'too large' and not s.loaded(0), '2 MB + 1 byte: FILE TOO LARGE')
    s.check(s.load(1, 'BIG.ATR') == 'ok', 'exactly 2 MB accepted')
    s.verify(big, False)
    s.check(s.load(6, 'TAPE.CAS', 'esc') == 'ok' and not s.loaded(0), 'cassette: big image ejected')
    return s

def case_limits():
    xex = random.Random(7).randbytes(800000)
    s = Session('limits', {'BIG.XEX': xex, 'D2.ATR': atr(600016, False, 8), 'S768.ATR': atr(768 << 10, False, 9), 'CART.CAR': CART})
    s.check(s.load(2, 'D2.ATR') == 'too large', '600K in D2: FILE TOO LARGE')
    s.check(s.load(5, 'CART.CAR') == 'closed', 'cartridge inserted')
    s.check(s.load(1, 'S768.ATR') == 'ok' and s.m.cfg[0x15] != 0 and s.m.sram[0x300000] == 0x96, '768K: in the disk slots, cartridge stays')
    s.check(s.load(1, 'BIG.XEX') == 'closed' and s.m.cfg[0x15] == 0, 'XEX 800000 bytes accepted, starts, cartridge ejected')
    s.check(bytes(s.m.sram[0x200000 + 400:0x200000 + 400 + len(xex)]) == xex, 'whole XEX in the SRAM')
    s.close()
    s.check(s.sector(4, 128) == xex[:128] and s.sector(6253, 128) == xex[-128:], 'first and last sector of the XEX')
    return s

def run(name):
    s = globals()[name]()
    return s.log, s.fails

if __name__ == '__main__':
    fails = 0
    with ProcessPoolExecutor(4) as pool:
        for log, f in pool.map(run, ['case_sd', 'case_dd', 'case_2mb', 'case_limits']):
            print('\n'.join(log)); fails += f
    print('TEST_A8_HUGE:', 'PASS' if not fails else f'{fails} FAILED')
    sys.exit(1 if fails else 0)
