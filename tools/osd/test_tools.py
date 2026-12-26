"""Unit tests of the tools themselves (assembler, 6502 model, SD / FAT32 models, system model).

Usage: python test_tools.py
SPDX-License-Identifier: GPL-3.0-or-later
"""
import os
import sys
import unittest

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)
import font
from asm import Assembler, AsmError, OPCODES
from cpu6502 import CPU
from sdmodel import SDCard, make_fat32, crc7, crc16, crc16_byte
from fatcheck import Fat
from a8model import A8OSD, SioHandler


def code(text, org=0x1000):
    a = Assembler()
    image = a.assemble(text, org)[0:0x10000 - org]
    return bytes(image[:a.end - org])


class TestAsm(unittest.TestCase):
    def test_opcode_table(self):
        codes = [c for modes in OPCODES.values() for c in modes.values()]
        self.assertEqual(len(codes), 151)
        self.assertEqual(len(set(codes)), 151)

    def test_modes(self):
        for text, expected in {
                'LDA #$12': 'a912', 'lda $12': 'a512', 'LDA $12,X': 'b512', 'LDA $12,y': 'b91200',
                'LDA $1234': 'ad3412', 'LDA $1234,x': 'bd3412', 'LDA ($12,X)': 'a112', 'LDA ( $12 ) , Y': 'b112',
                'STX $12,Y': '9612', 'LDX $1234,Y': 'be3412', 'STY $12,X': '9412', 'JMP ($1234)': '6c3412',
                'JMP $12': '4c1200', 'ASL': '0a', 'ROR A': '6a', 'LSR $10': '4610', 'INC $1234,X': 'fe3412',
                'LDA ($10+2)*2,X': 'b524', 'CMP #\';\'': 'c93b', "CMP #','": 'c92c', "CMP #'''": 'c927',
                'LDA #-1': 'a9ff', 'LDA #<-2': 'a9fe', 'LDA #>$1234+1': 'a912', 'LDA #(>$1234)+1': 'a913',
                'BRK': '00', 'BIT $D000 ; "comment': '2c00d0', 'x: BNE x': 'd0fe', 'JEQ $1234': 'd0034c3412',
                'JNE $1234': 'f0034c3412', 'JCS $1': '90034c0100', 'JCC $1': 'b0034c0100', 'JMI $1': '10034c0100',
                'JPL $1': '30034c0100'}.items():
            self.assertEqual(code(text).hex(), expected, text)

    def test_data(self):
        self.assertEqual(code('.byte 1, "a;b,\u00e9", \'c\', $FF ; x'), b'\x01a;b,\xe9c\xff')
        self.assertEqual(code('.asc "Az"\n.scr "Az",1'), b'Az\x01\x1a\x01')
        self.assertEqual(code('.word $1234, l\nl: .fill 2+1, $AA'), b'\x34\x12\x04\x10\xaa\xaa\xaa')

    def test_expressions(self):
        for text in ('1+2*3', '16-4-3', '7/2', '1|6&3', '1<<2+1', '$F0>>4&3', '(1+2)*3', '%101+$a', '100/7/2', '-3+10'):
            python = text.replace('$', '0x').replace('%', '0b').replace('/', '//')
            self.assertEqual(code('.byte ' + text)[0], eval(python), text)

    def test_symbols(self):
        a = Assembler()
        a.assemble('one: NOP\n@l: BNE @l\ntwo:\n@l: BNE @l\nC = D + 1\nD = two\nd = 7')
        self.assertEqual(a.sym, {'one': 0, 'one@l': 1, 'two': 3, 'two@l': 3, 'C': 4, 'D': 3, 'd': 7})
        self.assertEqual(a.end, 5)

    def test_zero_page_choice(self):
        self.assertEqual(code('a1 = $10\nLDA a1\nLDA b1\nb1 = $20').hex(), 'a510ad2000')
        self.assertEqual(code('LDA (b1),Y\nSTX b1,Y\nb1 = $20').hex(), 'b1209620')

    def test_image(self):
        a = Assembler()
        image = a.assemble('.org $8010\n.byte 1\n.org $8000\n.byte 2', 0x8000, 0x20)
        self.assertEqual(bytes(image), b'\x02' + b'\xff' * 15 + b'\x01' + b'\xff' * 15)
        self.assertEqual(a.end, 0x8011)

    def test_errors(self):
        for text in ('x: NOP\nx: NOP', 'x = 1\nx = 2', 'NOP\nLDA nope', 'NOP\nFOO', 'NOP\n.foo 1', 'NOP\nLDA #256',
                     'NOP\nSTA #1', 'NOP\nLDA (1),X', 'NOP\nBEQ $2000', 'NOP\n.byte "abc', 'NOP\n.fill zz, 1',
                     'NOP\nLDA 1 2', 'NOP\nLDA (1', 'NOP\nx = y', 'NOP\n.org $1000\n', 'NOP\nLDA ($1234),Y',
                     'NOP\nINX 5', 'NOP\nLDA', 'NOP\n.byte 1/0', 'NOP\n.byte 1,,2', 'NOP\n.byte "\u0142"', 'NOP\n?',
                     'NOP\nLDA @x', 'NOP\nA = 1', 'NOP\n.byte 10x'):
            with self.assertRaises(AsmError, msg=text) as e:
                code(text + '\nNOP' * ('.org' in text))
            if '.org' not in text:
                self.assertEqual(e.exception.line, 2, text)
        with self.assertRaises(AsmError):
            Assembler().assemble('.org $7FFF\nNOP', 0x8000, 0x8000)

    def test_branch_range(self):
        code('x: .fill 126, 0\nBNE x')
        code('BNE x\n.fill 127, 0\nx:')
        for text in ('x: .fill 127, 0\nBNE x', 'BNE x\n.fill 128, 0\nx:'):
            with self.assertRaisesRegex(AsmError, r'^Zeile [12]: Sprung zu weit'):
                code(text)

    def test_xexboot(self):
        a = Assembler()
        with open(os.path.join(here, 'xexboot.asm')) as f:
            image = a.assemble(f.read(), 0x700, 384)
        self.assertEqual(a.sym['len'], 0x709)
        self.assertEqual(image[:9], bytes([0, 3, 0, 7, a.sym['initrts'] & 255, a.sym['initrts'] >> 8, 0x4C,
                                           a.sym['start'] & 255, a.sym['start'] >> 8]))


class TestFont(unittest.TestCase):
    def test_font(self):
        rom = font.build()
        self.assertEqual(len(rom), 512)
        glyphs = [bytes(rom[c * 8:c * 8 + 8]) for c in range(64)]
        self.assertEqual(glyphs[32], bytes(8))
        self.assertEqual(glyphs[35], b'\xff' * 8)
        self.assertEqual(len(set(glyphs)), 64)
        self.assertEqual(font.text('Az09 @[\\]~_:#'), bytes([1, 26, 48, 57, 32, 0, 27, 28, 29, 30, 31, 58, 35]))


class TestCpu(unittest.TestCase):
    def trace(self, text, at=0x0200):
        """Runs `text` up to its label test, then one instruction; returns (CPU, memory, bus accesses)."""
        a = Assembler()
        mem = a.assemble(f'.org ${at:04X}\n{text}\n.org $FFFC\n.word ${at:04X}, $0400')
        log = []

        def rd(address):
            log.append(('r', address))
            return mem[address]

        def wr(address, value):
            log.append(('w', address, value))
            mem[address] = value

        cpu = CPU(rd, wr)
        for total in range(1, 10000):
            cpu.cycle()
            self.assertEqual(len(log), total)               # one access per cycle
            if cpu.start == a.sym['test'] and total > 7:
                break
        first = total - 1
        try:
            while cpu.start == a.sym['test']:
                cpu.cycle()
        except RuntimeError:                                # fetch from unused memory ($FF) after a jump
            self.assertNotEqual(cpu.start, a.sym['test'])
        return cpu, mem, log[first:-1]

    SETUP = 'LDX #1\nSTX $11\nLDY #$FF\nSTY $20\nLDY #1\nSTY $21\ntest: '

    def test_cycle_counts(self):
        for text, count in {
                'LDA #1': 2, 'LDA $10': 3, 'LDA $10,X': 4, 'LDA $1234': 4, 'LDA $1234,X': 4, 'LDA $12FF,X': 5,
                'LDA $12FF,Y': 5, 'LDA ($10,X)': 6, 'LDA ($10),Y': 6, 'LDA ($20),Y': 6, 'LDA ($21),Y': 5,
                'STA $1234,X': 5, 'STA $1234,Y': 5, 'STA ($10),Y': 6, 'STA ($10,X)': 6, 'STA $10': 3,
                'STA $10,X': 4, 'STX $10,Y': 4, 'STA $1234': 4, 'INC $10': 5, 'INC $10,X': 6, 'INC $1234': 6,
                'INC $1234,X': 7, 'ASL': 2, 'INX': 2, 'PHA': 3, 'PLA': 4, 'PHP': 3, 'PLP': 4, 'JMP $0300': 3,
                'JMP ($10)': 5, 'JSR $0300': 6, 'RTS': 6, 'RTI': 6, 'BRK': 7, 'BNE next': 3, 'BEQ next': 2,
                'BIT $1234': 4, 'CPX #0': 2}.items():
            _, _, log = self.trace(self.SETUP + text + '\nNOP\nnext: NOP')
            self.assertEqual(len(log), count, text)
        _, _, log = self.trace('LDX #1\ntest: BNE next\n.fill 20, 0\nnext: NOP', 0x02F0)
        self.assertEqual(log, [('r', 0x2F2), ('r', 0x2F3), ('r', 0x2F4), ('r', 0x208)])

    def test_bus(self):
        for text, expected in (
                ('INC $11', [('r', 0x11), ('w', 0x11, 1), ('w', 0x11, 2)]),
                ('STA $D0FF,X', [('r', 0xD000), ('w', 0xD100, 0)]),
                ('LDA $D0FF,X', [('r', 0xD000), ('r', 0xD100)]),
                ('LDA $D010,X', [('r', 0xD011)]),
                ('STA ($20),Y', [('r', 0x20), ('r', 0x21), ('r', 0x100), ('w', 0x200, 0)])):
            _, _, log = self.trace(self.SETUP + text)
            self.assertEqual(log[-len(expected):], expected, text)

    def test_jmp_indirect_wrap(self):
        cpu, _, _ = self.trace('LDA #3\nSTA $1000\nLDA #$45\nSTA $10FF\ntest: JMP ($10FF)')
        self.assertEqual(cpu.start, 0x0345)

    def test_decimal(self):
        cpu = CPU(lambda a: 0, lambda a, v: None)
        bcd = lambda n: n // 10 << 4 | n % 10
        cpu.d = 1
        for a in range(100):
            for b in range(100):
                for carry in (0, 1):
                    cpu.a, cpu.c = bcd(a), carry
                    cpu._adc(bcd(b))
                    self.assertEqual((cpu.a, cpu.c), (bcd((a + b + carry) % 100), a + b + carry > 99))
                    cpu.a, cpu.c = bcd(a), carry
                    cpu._sbc(bcd(b))
                    self.assertEqual((cpu.a, cpu.c), (bcd((a - b - 1 + carry) % 100), a - b - 1 + carry >= 0))
        cpu.a, cpu.c = 0x99, 0                              # NMOS: Z from the binary sum, N before correction
        cpu._adc(0x01)
        self.assertEqual((cpu.a, cpu.c, cpu.z, cpu.n), (0, 1, 0, 1))

    def test_illegal(self):
        with self.assertRaisesRegex(RuntimeError, 'illegal opcode'):
            self.trace('test: .byte $02')


class TestFat(unittest.TestCase):
    FILES = {'A.ATR': bytes(range(256)) * 50, 'DIR/SUB/B.ATR': b'deep', 'EMPTY.BIN': b'', '/TOP.TXT': b'root',
             'DIR/LONGNA~1.ROM|A long name, 26 characters.rom': b'x' * 512, 'POLSKI~1.ATR|\u017b\u00f3\u0142w.atr': b'w',
             'THIRTE~1.TXT|123456789.abc': b'13'}

    def test_images(self):
        for options in ({}, dict(fragment=True), dict(mbr=False, spc=8), dict(occupied=300, fragment=True, spc=2),
                        dict(dirs_first=True, fragment=True), dict(spc=64, total_mb=128)):
            img = make_fat32(self.FILES, **options)
            self.assertEqual(img, make_fat32(self.FILES, **options), 'reproducible')
            f = Fat(img)
            self.assertEqual(f.check(lost_ok='occupied' in options), [], options)
            for key, data in self.FILES.items():
                path, _, long = key.partition('|')
                e = f.path(path if path[0] == '/' else '/ATARI/' + path)
                self.assertEqual((f.read(e), e.size, e.long), (data, len(data), long), (key, options))
            self.assertIsNone(f.path('/ATARI/NOPE.ATR'))
            chain = f.chain(f.path('/ATARI/A.ATR').cluster)
            straight = chain == list(range(chain[0], chain[0] + len(chain)))
            self.assertEqual(straight, not options.get('fragment'), options)
            names = [e.name for e in f.entries(f.path('/ATARI').cluster)][2:]
            self.assertEqual(names.index(b'DIR        ') == 0, bool(options.get('dirs_first')))
            if 'occupied' in options:
                self.assertGreater(min(chain), 302)

    def test_no_subdir_and_many_files(self):
        img = make_fat32({f'F{n}.ATR|file number {n} with a long name.atr': bytes([n]) for n in range(200)}, subdir='')
        f = Fat(img)
        self.assertEqual(f.check(), [])
        self.assertEqual(f.read(f.path('/F199.ATR')), bytes([199]))
        self.assertGreater(len(f.chain(f.root)), 1)

    def test_checker_finds_errors(self):
        img = make_fat32(self.FILES)
        f = Fat(img)
        a = f.path('/ATARI/A.ATR').cluster
        img[f.fat_at + 4 * a] ^= 1
        self.assertNotEqual(f.check(), [])


class TestCard(unittest.TestCase):
    def command(self, card, number, argument=0, answer=1):
        c = [0x40 | number, *argument.to_bytes(4, 'big')]
        for b in c + [crc7(c)]:
            card.xfer(b)
        for _ in range(9):
            r1 = card.xfer(0xFF)
            if not r1 & 0x80:
                return [r1] + [card.xfer(0xFF) for _ in range(answer - 1)]
        return None

    def ready(self, card, hcs=0x40000000):
        for _ in range(10):
            card.xfer(0xFF)
        card.select(True)
        self.assertEqual(self.command(card, 0), [1])
        tries = 0
        while True:
            tries += 1
            self.command(card, 55)
            if self.command(card, 41, hcs) == [0] or tries > 20:
                return tries

    def read(self, card, address):
        self.assertEqual(self.command(card, 17, address), [0])
        while (token := card.xfer(0xFF)) != 0xFE:
            self.assertEqual(token, 0xFF)
        return bytes(card.xfer(0xFF) for _ in range(514))

    def test_crc(self):
        self.assertEqual(crc7([0x40, 0, 0, 0, 0]), 0x95)
        self.assertEqual(crc7([0x48, 0, 0, 1, 0xAA]), 0x87)
        self.assertEqual(crc16(b'\xff' * 512), 0x7FA1)
        crc = 0
        for b in b'123456789':
            crc = crc16_byte(crc, b)
        self.assertEqual((crc, crc16(b'123456789')), (0x31C3, 0x31C3))

    def test_protocol(self):
        for sdhc in (True, False):
            img = bytearray(os.urandom(1 << 20))
            card = SDCard(img, sdhc=sdhc, ncr=3, token_delay=5, strict=True)
            self.assertEqual(self.ready(card), 3)
            self.assertEqual(self.command(card, 8, 0x1AA, 5), [0, 0, 0, 1, 0xAA])
            self.assertEqual(self.command(card, 58, 0, 5)[1], 0xC0 if sdhc else 0x80)
            unit = 1 if sdhc else 512
            data = self.read(card, 7 * unit)
            self.assertEqual(data[:512], img[7 * 512:8 * 512])
            self.assertEqual(crc16(data), 0)
            self.assertEqual(self.command(card, 17, 4096 * unit), [0x40])
            self.assertEqual(self.command(card, 13), [4])
            new = os.urandom(512)
            self.assertEqual(self.command(card, 24, 9 * unit), [0])
            for b in b'\xff\xfe' + new + b'\0\0':
                card.xfer(b)
            self.assertEqual(card.xfer(0xFF) & 0x1F, 5)
            self.assertEqual(card.xfer(0xFF), 0)
            while not card.xfer(0xFF):
                pass
            self.assertEqual(img[9 * 512:10 * 512], new)
            self.assertEqual((card.reads, card.writes), (1, 1))
            card.corrupt = {2}
            self.assertNotEqual(crc16(self.read(card, 7 * unit)), 0)
            self.assertEqual(crc16(self.read(card, 7 * unit)), 0)
            card.select(False)
            self.assertEqual(card.xfer(0x40), 0xFF)

    def test_idle(self):
        card = SDCard(bytearray(1 << 20))
        self.assertEqual(self.ready(card, hcs=0), 21)       # SDHC card, host without HCS: never ready
        self.assertEqual(self.command(card, 17), [5])


class TestSystem(unittest.TestCase):
    def machine(self, text, **options):
        rom = Assembler().assemble('.org $8000\n' + text + '\n.org $FFFC\n.word $8000', 0x8000, 0x8000)
        return A8OSD(rom=rom, **options)

    def test_registers(self):
        m = self.machine("""
            LDA #1
            STA $D010
            LDA #$34            ; SRAM $001234 = $77, read back
            STA $D020
            LDA #$12
            STA $D021
            LDA #0
            STA $D022
            LDA #$77
            STA $D023
            wait: LDA $D025
            BMI wait
            LDA #$34
            STA $D020
            STA $D024
            LDA $D023
            STA $00
            LDA #$40            ; boot ROM $4000, $4001
            STA $D029
            LDA #0
            STA $D028
            LDA $D02B
            STA $01
            LDA $D02B
            STA $02
            LDA $6000
            STA $03
            LDA #$C1            ; inverse A on the screen
            AND #$8F
            STA $1021
            LDX #0
            copy: LDA $D000,X
            STA $0400,X
            INX
            CPX #13
            BNE copy
            LDA $D012
            STA $05
            JMP copy-2""")
        m.press(('f12', 'Q', 'fire', 'break', 'reset'), 1, 0)
        self.assertEqual(m.ctrl_log[0][1], 1)
        self.assertEqual(m.sram[0x1234], 0x77)
        self.assertEqual(bytes(m.ram[0:4]), bytes([0x77, m.boot[0x4000], m.boot[0x4001], 0xFF]))
        self.assertEqual(m.text().split('\n')[1][1], 'a')
        self.assertTrue(all(len(line) == 32 for line in m.text().split('\n')))
        self.assertEqual(bytes(m.ram[0x400:0x40D]), bytes([0, 0, 1, 0x20, 0, 0, 0, 0, 0x10, 0, 4, 0x80, 0]))
        m.frames(2)
        self.assertEqual(m.ram[0x400:0x40D], bytes(13))
        self.assertEqual(m.ram[5], 2)

    def test_misuse(self):
        for text, message in (('STA $D018\nSTA $D018', 'SPI: start while'),
                              ('LDA #2\nSTA $D019\nSTA $D018\nLDX #2\nw: DEX\nBNE w\nLDA $D018', 'without polling'),
                              ('STA $D023\nw: JMP w\n', None),
                              ('INC $D023', 'SRAM: write while'),
                              ('w: STA $D040\nJMP w', 'full transmit'),
                              ('STA $D012', 'no write function')):
            m = self.machine(text + '\nend: JMP end')
            if message:
                with self.assertRaisesRegex(AssertionError, message):
                    m.run(10000)
            else:
                m.run(10000)
        with self.assertRaises(TimeoutError):
            self.machine('e: JMP e').run_until(lambda: False, limit_frames=2)

    def test_spi_card(self):
        """Card initialisation and a sector read with a small driver."""
        img = bytearray(os.urandom(1 << 20))
        driver = """
            LDA #0
            STA $D019
            LDX #12
            clk: JSR ff
            DEX
            BNE clk
            LDA #CS
            STA $D019
            LDX #0
            JSR cmd
            init: LDX #6
            JSR cmd
            LDX #12
            JSR cmd
            CMP #0
            BNE init
            LDA #CS+2
            STA $D019
            LDX #18
            JSR cmd
            tok: JSR ff
            CMP #$FE
            BNE tok
            STA $D01A
            LDX #0
            r1: JSR ff
            STA $2000,X
            INX
            BNE r1
            r2: JSR ff
            STA $2100,X
            INX
            BNE r2
            JSR ff
            JSR ff
            LDA $D01A
            ORA $D01B
            STA $10
            LDA #1
            STA $D010
            end: JMP end
            cmd: LDY #6
            @l: LDA table,X
            JSR send
            INX
            DEY
            BNE @l
            @r: JSR ff
            BMI @r
            RTS
            ff: LDA #$FF
            send: STA $D018
            @w: LDA $D019
            BMI @w
            LDA $D018
            RTS
            table: .byte $40,0,0,0,0,$95, $77,0,0,0,0,1, $69,$40,0,0,0,1, $51,0,0,0,3,1"""
        for select in (1, 5):
            card = SDCard(img, strict=True)
            m = self.machine(f'CS = {select}\n' + driver, **{'sd' if select == 1 else 'sd2': card})
            m.run_until(lambda: m.ctrl_log, limit_frames=100)
            self.assertEqual(m.ram[0x2000:0x2200], img[1536:2048])
            self.assertEqual(m.ram[0x10], 0)

    def test_sio(self):
        m = self.machine("""
            LDA #93
            STA $D044
            loop: LDA $D043         ; copy the receive FIFO: count to $0400, byte to $0500
            LDA $D060
            LSR
            BCS loop
            LDA $D042
            STA $0500,X
            LDA $D060
            STA $0400,X
            INX
            CPX #6
            BNE loop
            LDA #$41
            STA $D040
            LDA #$43
            STA $D040
            JMP loop""")
        m.run(10)
        m.cpu.x = 0
        m.sio.command(0x31, 0x52, 0xF0, 0xF0)
        m.run_until(lambda: len(m.sio.got) == 2)
        self.assertEqual(m.sio.div, 93)
        self.assertEqual(bytes(m.ram[0x400:0x406]), bytes([1, 2, 3, 4, 5, 5]))
        self.assertEqual(bytes(m.ram[0x500:0x505]), bytes([0x31, 0x52, 0xF0, 0xF0, 0x65]))
        self.assertEqual(m.sio.got, [0x41, 0x43])
        self.assertFalse(m.sio.command_error)
        m.sio.data(b'ab')
        m.run(SioHandler.BYTE_CYC * 4)
        self.assertEqual(bytes(m.ram[0x406:0x409] + m.ram[0x506:0x509]), b'\0\0\0ab\xc3')
        self.assertEqual(m.sio.lost, [])

    def test_tape(self):
        word = lambda w: ''.join(f'LDA #{w >> 8 * k & 255}\nSTA $D0{0x30 + k:02X}\n' for k in range(4))
        m = self.machine('LDA #0\nSTA $D034\n' + word(1) + word(1000 << 1) + word(5000 << 1 | 1) + word(0)
                         + 'LDA $D034\nSTA $10\nend: JMP end')
        m.tape.motor = 1
        m.run(200)
        self.assertEqual(m.ram[0x10], 4)
        m.run(2000)
        self.assertEqual([(level, d) for _, level, d in m.tape.played], [(0, 1000), (1, 5000)])
        self.assertEqual(m.tape.played[1][0] - m.tape.played[0][0], 250)
        self.assertEqual([a for _, a in m.tape.markers], [1, 0])
        self.assertEqual([motor for _, motor in m.tape.pushes], [1] * 4)
        self.assertEqual(m.tape.status(), 5)


if __name__ == '__main__':
    unittest.main()
