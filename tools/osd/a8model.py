"""Model of the OSD processor system (rtl/osd/osd_a8.vhd) with its surroundings, for firmware tests:
6502, RAM, I/O registers, 4 MB SRAM, two SD cards, sio_handler, tape_handler.

    m = A8OSD(SDCard(image))
    m.run_until(lambda: not m.ctrl & 2)
    m.press('f12'); print(m.text())

Time is counted in CPU cycles (clk_sys / 4). The tape runs in real time, SIO and the frame counter run ten
times faster than on the board, SPI transfers about twice (see SPI_CYC).

SPDX-License-Identifier: GPL-3.0-or-later
"""
import bisect
import json
import os
import sys
from collections import deque

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import build_fw
from cpu6502 import CPU
from sdmodel import crc16_byte

FRAME = 14180                               # CPU cycles per count of the frame register
REAL_FRAME = 141800                         # the same on the board

# PS/2 navigation keys: bits of registers $0B / $0C
PS2_NAV = {name: 1 << bit for bit, name in enumerate(
    'up down left right enter esc space f12 pgup pgdn backspace home end f11'.split())}
# buttons: bits of register $0A
BUTTONS = {'drive': 1, 'nmi': 2, 'reset': 4, 'start': 8}
# joystick in the left connector: bits of register $08
JOYSTICK = {'joy up': 1, 'joy down': 2, 'joy left': 4, 'joy right': 8, 'fire': 16}
# membrane: name -> (row, column)
_MATRIX = ('CAPS Z X C V EXTEND UP', 'A S D F G CAPSLOCK GRAPH', 'Q W E R T TRUEVIDEO INVVIDEO',
           '1 2 3 4 5 BREAK EDIT', '0 9 8 7 6 ; "', 'P O I U Y , .', 'ENTER L K J H DELETE RIGHT',
           'SPACE SYM M N B LEFT DOWN')
MEMBRANE = {name: (row, column) for row, names in enumerate(_MATRIX) for column, name in enumerate(names.split())}
ALIAS = {'break': 'BREAK'}


class SioHandler:
    """rtl/sioemu/sio_handler.vhdl at the level of whole bytes, and the Atari at the other end of the cable.

    rx     receive FIFO: (command count, byte). Bytes sent while SIO COMMAND is active have the counts 1, 2 ...;
           the end of the command adds one more entry with the last count. Data frames have count 0.
    got    bytes the Atari has received
    div    transmit divisor in use
    lost   bytes from the Atari that the hardware did not take (transmitter busy or FIFO full)
    """

    BYTE_CYC = 376                          # a tenth of 10 * 94 * 16 / 4 (divisor 93), like FRAME
    DEPTH = 256

    def __init__(self, now):
        self._now = now                     # function: current CPU cycle
        self.rx = []
        self.tx = deque()
        self.got = []
        self.lost = []
        self.div = self._new_div = 0
        self._div_at = 0                    # a new divisor needs an idle bit time (376 cycles) before the next byte
        self.tx_divs = []                   # divisor every answer byte was sent with
        self.receive_div = 0                # measured bit time of the Atari
        self.atari_div = 93                 # bit time the Atari sends with
        self.command_error = False          # command without exactly five bytes
        self._sending = None                # (cycle of the end, byte)
        self._incoming = deque()            # (cycle, count, byte, end of command)
        self._result = 0                    # last register read (16 bit)

    # ---- Atari side ----
    @staticmethod
    def cksum(data):
        """SIO checksum: sum with the carry added again."""
        total = 0
        for b in data:
            total += b
            if total > 0xFF:
                total -= 0xFF
        return total

    def _send(self, data, command):
        time = max([self._now()] + [item[0] for item in self._incoming])
        for number, b in enumerate(data, 1):
            time += self.BYTE_CYC
            self._incoming.append((time, number if command else 0, b, False))
        if command:                         # COMMAND goes high: the shift register is stored once more
            self._incoming.append((time + self.BYTE_CYC // 4, len(data), 0xC0 | data[-1] >> 2, True))

    def command(self, dev, cmd, aux1, aux2):
        """Sends a command frame (four bytes and checksum, COMMAND line active)."""
        frame = [dev, cmd, aux1, aux2]
        self._send(frame + [self.cksum(frame)], True)

    def data(self, data):
        """Sends a data frame with checksum."""
        data = list(data)
        self._send(data + [self.cksum(data)], False)

    # ---- time ----
    def sync(self):
        """Processes everything up to the current cycle, in the right order."""
        now = self._now()
        while True:
            sent = self._sending[0] if self._sending else now + 1
            arrived = self._incoming[0][0] if self._incoming else now + 1
            if min(sent, arrived) > now:
                break
            if sent <= arrived:
                self.got.append(self._sending[1])
                self._sending = (sent + self.BYTE_CYC, self.tx.popleft()) if self.tx else None
            else:
                _, count, b, end = self._incoming.popleft()
                if self.tx or len(self.rx) >= self.DEPTH:
                    self.lost.append(b)
                    continue
                self.receive_div = self.atari_div
                self.rx.append((count, b))
                if end and count != 5:
                    self.command_error = True
        if self.div != self._new_div and not self.tx and not self._sending and now >= self._div_at:
            self.div = self._new_div

    # ---- OSD side ----
    @classmethod
    def _status(cls, fifo):
        count = len(fifo)
        full = count >= cls.DEPTH
        return full << 9 | (count == 0) << 8 | (0xFF if full else count)

    def read(self, register):
        """Register read; returns the low byte, high() gives the high byte."""
        self.sync()
        register &= 15
        if register == 1:
            self._result = self._status(self.tx)
        elif register == 2 and self.rx:     # empty: the result register keeps its value
            count, b = self.rx.pop(0)
            self._result = count << 8 | b
        elif register == 3:
            self._result = self._status(self.rx)
        elif register == 4:
            self._result = self.receive_div
        elif register == 5:
            self._result = self.command_error << 1
            self.command_error = False
        return self._result & 0xFF

    def high(self):
        return self._result >> 8

    def write(self, register, value):
        self.sync()
        register &= 15
        if register == 0:
            assert len(self.tx) < self.DEPTH, 'SIO: write to a full transmit FIFO'
            if self.div != self._new_div and not self._sending and self._now() >= self._div_at:
                self.div = self._new_div
            self.tx_divs.append(self.div)
            if self._sending:
                self.tx.append(value)
            else:
                self._sending = (self._now() + self.BYTE_CYC, value)
        elif register == 4:
            self._new_div = value
            self._div_at = self._now() + 376


class Tape:
    """rtl/sioemu/tape_handler.vhdl: FIFO of pulse words, and a record of what was played.

    motor     input, 1 = cassette motor on
    pushes    (cycle, motor) of every word written
    markers   (cycle, active) of every marker word
    played    (cycle, level, duration): duration = bits 31:1 of the word, the pulse takes one clock more
    """

    DEPTH = 256

    def __init__(self, now):
        self._now = now
        self.motor = 0
        self.pushes = []
        self.markers = []
        self.played = []
        self.active = 0
        self._reset = True
        self._fifo = deque()                # (clock of the write, word)
        self._idle_at = 0                   # clock at which the current pulse ends

    def sync(self):
        now = self._now() * 4
        while self._fifo and max(self._idle_at, self._fifo[0][0]) <= now:
            written, word = self._fifo.popleft()
            start = max(self._idle_at, written)
            if word >> 2 == 0:
                self.active = word & 1
                self.markers.append((start // 4, self.active))
                self._idle_at = start + 1
            else:
                self.played.append((start // 4, word & 1, word >> 1))
                self._idle_at = start + (word >> 1) + 1

    def push(self, word):
        self.sync()
        self.pushes.append((self._now(), self.motor))
        if not self._reset:
            assert len(self._fifo) < self.DEPTH, 'tape: write to a full FIFO'
            self._fifo.append((self._now() * 4, word))

    def reset(self, on):
        self.sync()
        self._reset = on
        if on:
            self._fifo.clear()
            self._idle_at = 0
            self.active = 0

    def status(self):
        self.sync()
        return (not self._fifo) | (len(self._fifo) >= self.DEPTH) << 1 | bool(self.motor) << 2


class A8OSD:
    """The OSD processor system. All public attributes may be read and changed by the tests.

    ram        CPU memory, index = address (RAM, screen; the ROM is there too)
    sram       4 MB SRAM         boot   boot ROM
    sd, sd2    cards (None = no card)
    sio, tape  see SioHandler, Tape
    ctrl       register $D010;   ctrl_log   (cycle, value) of every write to it
    cfg        other settings: {0x11: CFG0, 0x13: CFG1, 0x14: speed, 0x15 / 0x16: cartridges, 0x17: CFG2}
    palette    {(colour bits, index): value}
    cyc        CPU cycles since the start
    """

    SPI_CYC = {True: 8, False: 40}          # CPU cycles per SPI byte in the model: fast, slow
    SPI_REAL = {True: 17, False: 161}       # on the board; checked if the firmware does not poll the busy bit
    SRAM_CYC = 3

    def __init__(self, sd=None, sd2=None, rom=None, boot=None):
        if rom is None:
            name = os.path.join(here, 'osd_a8.bin')
            if not os.path.exists(name):
                raise FileNotFoundError('osd_a8.bin is missing, run build_fw.py first')
            if os.path.exists(build_fw.SOURCE) and os.path.getmtime(build_fw.SOURCE) > os.path.getmtime(name):
                print('warning: osd_a8.asm is newer than osd_a8.bin, run build_fw.py', file=sys.stderr)
            with open(name, 'rb') as f:
                rom = f.read()
        self.boot = bytes(boot if boot is not None else build_fw.boot_rom())
        # RAM and SRAM start with garbage, so that missing initialisation is found
        self.ram = bytearray(b'\xFF' * 0x10000)
        for first, end in ((0x0000, 0x1200), (0x2000, 0x6000)):
            self.ram[first:end] = b'\x55' * (end - first)
        self.ram[0x8000:0x10000] = rom
        self.sram = bytearray(b'\xAA' * (4 << 20))
        self.sd, self.sd2 = sd, sd2
        self.cyc = 0
        self._frame_base, self._frame_from, self._frame_len = 0, 0, FRAME
        self.sio = SioHandler(self._now)
        self.tape = Tape(self._now)

        self.nav = self.buttons = self.joy_left = self.joy_right = 0        # inputs
        self.membrane = bytearray(8)
        self.ctrl = 0x02
        self.sio_fast = 0                        # POKEY divisor for faster disks
        self.drive_log = []                      # drive sound: (cycle, head steps)
        self.ctrl_log = []
        self.cfg = {0x11: 0x01, 0x13: 0x11, 0x14: 0x01, 0x15: 0x00, 0x16: 0x00, 0x17: 0x00}
        self.palette = {}
        self._palette_index = self._palette_colour = 0

        self._spi_control = 0
        self._spi_received = 0xFF
        self._spi_crc = 0
        self._spi_ready = self._spi_real = 0    # cycle at which the byte is done: model, board
        self._sram_address = 0
        self._sram_data = 0xFF
        self._sram_ready = 0
        self._boot_address = 0
        self._tape_word = bytearray(3)

        self.cpu = CPU(self._read, self._write)

    def _now(self):
        return self.cyc

    # ---- bus -----------------------------------------------------------------------------------------
    def _read(self, address):
        if address & 0xFF00 == 0xD000:
            return self._io_read(address & 0xFF)
        return self.ram[address]

    def _write(self, address, value):
        if address < 0x1200 or 0x2000 <= address < 0x6000:
            self.ram[address] = value
        elif address & 0xFF00 == 0xD000:
            self._io_write(address & 0xFF, value)

    def _io_read(self, r):
        if r < 0x08:
            return self.membrane[r]
        if r == 0x18:
            self._spi_wait('read of the received byte')
            return self._spi_received
        if r == 0x19:
            if self.cyc < self._spi_ready:
                return self._spi_control | 0x80
            self._spi_real = 0                              # busy bit polled
            return self._spi_control
        if r == 0x25:
            return 0x80 if self.cyc < self._sram_ready else 0x00
        if r == 0x23:
            self._sram_wait('read of the data')
            return self._sram_data
        if r == 0x12:
            return self._frame_base + (self.cyc - self._frame_from) // self._frame_len & 0xFF
        if 0x40 <= r < 0x60:
            return self.sio.read(r - 0x40)
        if r == 0x60:
            return self.sio.high()
        if r == 0x2B:
            address = self._boot_address
            self._boot_address = address + 1 & 0xFFFF
            return self.boot[address] if address < len(self.boot) else 0xFF
        if r == 0x34:
            return self.tape.status()
        if r in (0x1A, 0x1B):
            self._spi_wait('read of the CRC')
            return self._spi_crc >> 8 * (r - 0x1A) & 0xFF
        if r == 0x10:
            return self.ctrl
        if r in self.cfg:
            return self.cfg[r]
        return {0x08: self.joy_left, 0x09: self.joy_right, 0x0A: self.buttons,
                0x0B: self.nav & 0xFF, 0x0C: self.nav >> 8}.get(r, 0xFF)

    def _io_write(self, r, value):
        if r == 0x18:
            self._spi_wait('start')
            self._spi_transfer(value)
        elif r == 0x23:
            self._sram_wait('write')
            self.sram[self._sram_address] = value
            self._sram_started()
        elif r == 0x24:
            self._sram_wait('read start')
            self._sram_data = self.sram[self._sram_address]
            self._sram_started()
        elif 0x20 <= r <= 0x22:
            self._sram_wait('address change')
            shift = 8 * (r - 0x20)
            self._sram_address = (self._sram_address & ~(0xFF << shift) | value << shift) & 0x3FFFFF
        elif r == 0x19:
            self._spi_wait('chip select change')
            self._spi_control = value & 7
            for card, wanted in ((self.sd, 0), (self.sd2, 4)):
                if card is not None:
                    card.select(bool(value & 1) and value & 4 == wanted)
        elif r == 0x1A:
            self._spi_wait('CRC clear')
            self._spi_crc = 0
        elif 0x40 <= r < 0x60:
            self.sio.write(r - 0x40, value)
        elif 0x30 <= r <= 0x32:
            self._tape_word[r - 0x30] = value
        elif r == 0x33:
            self.tape.push(int.from_bytes(self._tape_word, 'little') | value << 24)
        elif r == 0x34:
            self.tape.reset(bool(value & 1))
        elif r == 0x36:
            self.sio_fast = value
        elif r == 0x35:
            self.drive_log.append((self.cyc, value))
        elif r == 0x10:
            self.ctrl = value
            self.ctrl_log.append((self.cyc, value))
        elif r in self.cfg:
            self.cfg[r] = value & 0x3F if r == 0x14 else value
        elif r == 0x28:
            self._boot_address = self._boot_address & 0xFF00 | value
        elif r == 0x29:
            self._boot_address = self._boot_address & 0x00FF | value << 8
        elif r == 0x2C:
            self._palette_index = value
        elif r == 0x2D:
            self._palette_colour = value & 0x7F
        elif r == 0x2E:
            self.palette[value & 7, self._palette_index] = self._palette_colour
        else:
            raise AssertionError(f'write to $D0{r:02X}, which has no write function')

    # ---- SPI, SRAM -----------------------------------------------------------------------------------
    def _spi_wait(self, what):
        assert self.cyc >= self._spi_ready, f'SPI: {what} while a byte is running'
        assert self.cyc >= self._spi_real, f'SPI: {what} without polling the busy bit, too early for the board'

    def _spi_transfer(self, value):
        received = 0xFF
        for card in (self.sd, self.sd2):
            if card is not None:
                received &= card.xfer(value)
        self._spi_received = received
        self._spi_crc = crc16_byte(self._spi_crc, received)
        fast = bool(self._spi_control & 2)
        self._spi_ready = self.cyc + self.SPI_CYC[fast]
        self._spi_real = self.cyc + self.SPI_REAL[fast]

    def _sram_wait(self, what):
        assert self.cyc >= self._sram_ready, f'SRAM: {what} while an access is running'

    def _sram_started(self):
        self._sram_address = self._sram_address + 1 & 0x3FFFFF
        self._sram_ready = self.cyc + self.SRAM_CYC

    @staticmethod
    def symbol(name):
        """Address of a firmware label or variable, from osd_a8.sym."""
        with open(os.path.join(here, 'osd_a8.sym')) as f:
            return json.load(f)[name]

    # ---- running -------------------------------------------------------------------------------------
    def where(self, address=None):
        """Name of the program position, from osd_a8.sym if it is there."""
        address = self.cpu.start if address is None else address
        try:
            with open(os.path.join(here, 'osd_a8.sym')) as f:
                labels = sorted((v, k) for k, v in json.load(f).items() if 0x8000 <= v <= 0xFFFF)
        except (OSError, ValueError):
            labels = []
        k = bisect.bisect_right(labels, (address, '\x7F')) - 1
        return f'${address:04X}' + (f' = {labels[k][1]}+{address - labels[k][0]}' if k >= 0 else '')

    def frame_length(self, cycles):
        """Changes the speed of the frame register from now on (REAL_FRAME: as on the board)."""
        self._frame_base += (self.cyc - self._frame_from) // self._frame_len
        self._frame_from, self._frame_len = self.cyc, cycles

    def run(self, n):
        """Runs n CPU cycles."""
        step = self.cpu.cycle
        try:
            for self.cyc in range(self.cyc, self.cyc + n):
                step()
        except (AssertionError, RuntimeError) as e:
            raise type(e)(f'{e} [instruction at {self.where()}, cycle {self.cyc}]') from e
        if n > 0:
            self.cyc += 1
        self.sio.sync()
        self.tape.sync()

    def frames(self, n):
        """Runs n frames (counts of the frame register)."""
        self.run(n * FRAME)

    def run_until(self, cond, limit_frames=1000, step=FRAME):
        """Runs until cond() is true, looking every `step` cycles; TimeoutError after limit_frames."""
        end = self.cyc + limit_frames * FRAME
        while not cond():
            if self.cyc >= end:
                raise TimeoutError(f'condition not met after {limit_frames} frames, program at {self.where()}, '
                                   f'screen:\n{self.text()}')
            self.run(step)

    # ---- user ------------------------------------------------------------------------------------------
    def _input(self, name, on):
        name = ALIAS.get(name, name)
        if name in MEMBRANE:
            row, column = MEMBRANE[name]
            self.membrane[row] = self.membrane[row] & ~(1 << column) | on << column
            return
        for table, register in ((PS2_NAV, 'nav'), (BUTTONS, 'buttons'), (JOYSTICK, 'joy_left')):
            if name in table:
                setattr(self, register, getattr(self, register) & ~table[name] | on * table[name])
                return
        raise ValueError(f'unknown key {name}')

    def press(self, kind, hold=3, gap=10):
        """Holds a key for `hold` frames, then waits `gap` frames. Lower case names: PS/2 keys (PS2_NAV),
        buttons, joystick, 'break'; upper case names: membrane keys. A tuple presses several keys."""
        names = (kind,) if isinstance(kind, str) else kind
        for name in names:
            self._input(name, True)
        self.frames(hold)
        for name in names:
            self._input(name, False)
        self.frames(gap)

    def text(self):
        """The OSD screen, 16 lines of 32 characters; inverse letters are lower case."""
        def character(code):
            c = code & 0x3F
            ch = chr(c) if c >= 32 else '@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]~_'[c]
            return ch.lower() if code & 0x80 else ch
        rows = (self.ram[0x1000 + 32 * r:0x1020 + 32 * r] for r in range(16))
        return '\n'.join(''.join(map(character, row)) for row in rows)
