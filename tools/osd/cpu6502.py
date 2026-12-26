"""NMOS 6502 model: official opcodes, one bus access per clock cycle, including the dummy accesses.

    cpu = CPU(rd, wr)       rd(address) -> byte, wr(address, byte)
    cpu.cycle()             one clock cycle = exactly one call of rd or wr

The first seven cycles are the reset sequence. Interrupt inputs do not exist (BRK works).

SPDX-License-Identifier: GPL-3.0-or-later
"""


class CPU:
    """Registers: a, x, y, sp, pc; flags as separate attributes n, v, d, i, z, c (values 0 / 1)."""

    def __init__(self, rd, wr):
        self.rd = rd
        self.wr = wr
        self.a = self.x = self.y = 0
        self.sp = 0
        self.pc = 0
        self.n = self.v = self.d = self.z = self.c = 0
        self.i = 1
        self.start = 0                      # address of the current instruction
        self._table = self._decode_table()
        self.cycle = self._sequence().__next__

    # ---- status register -------------------------------------------------------------------------
    @property
    def p(self):
        """Status register as PHP pushes it (bits 5 and 4 set)."""
        return (self.n << 7 | self.v << 6 | 0x30 | self.d << 3 | self.i << 2 | self.z << 1 | self.c)

    @p.setter
    def p(self, value):
        self.n, self.v = value >> 7 & 1, value >> 6 & 1
        self.d, self.i, self.z, self.c = (value >> k & 1 for k in (3, 2, 1, 0))

    def _nz(self, value):
        self.n = value >> 7
        self.z = 1 if value == 0 else 0

    # ---- the clock: every yield ends one cycle ------------------------------------------------------
    def _sequence(self):
        rd = self.rd
        table = self._table
        for address in (self.pc, self.pc):
            rd(address)
            yield
        for _ in range(3):                  # the three pushes of an interrupt, as reads
            rd(0x100 | self.sp)
            self.sp = self.sp - 1 & 0xFF
            yield
        low = rd(0xFFFC)
        yield
        self.pc = low | rd(0xFFFD) << 8
        yield
        while True:
            self.start = pc = self.pc
            opcode = rd(pc)
            self.pc = pc + 1 & 0xFFFF
            entry = table[opcode]
            if entry is None:
                raise RuntimeError(f'illegal opcode ${opcode:02X} at ${pc:04X}')
            yield
            yield from entry[0](*entry[1:])

    # ---- operand addresses: generators that return the address ---------------------------------------
    def _next_byte(self):
        """Address of the next program byte."""
        pc = self.pc
        self.pc = pc + 1 & 0xFFFF
        return pc

    def _zero(self, _always):
        address = self.rd(self._next_byte())
        yield
        return address

    def _zero_x(self, _always):
        base = self.rd(self._next_byte())
        yield
        self.rd(base)
        yield
        return base + self.x & 0xFF

    def _zero_y(self, _always):
        base = self.rd(self._next_byte())
        yield
        self.rd(base)
        yield
        return base + self.y & 0xFF

    def _absolute(self, _always):
        low = self.rd(self._next_byte())
        yield
        high = self.rd(self._next_byte())
        yield
        return low | high << 8

    def _indexed(self, base, index, always):
        """Adds the index; the read from the uncorrected address happens on a page crossing or always."""
        address = base + index & 0xFFFF
        guess = base & 0xFF00 | address & 0xFF
        if always or guess != address:
            self.rd(guess)
            yield
        return address

    def _absolute_x(self, always):
        base = yield from self._absolute(always)
        return (yield from self._indexed(base, self.x, always))

    def _absolute_y(self, always):
        base = yield from self._absolute(always)
        return (yield from self._indexed(base, self.y, always))

    def _pointer(self, zero):
        low = self.rd(zero)
        yield
        high = self.rd(zero + 1 & 0xFF)
        yield
        return low | high << 8

    def _indirect_x(self, always):
        zero = yield from self._zero_x(always)
        return (yield from self._pointer(zero))

    def _indirect_y(self, always):
        zero = yield from self._zero(always)
        base = yield from self._pointer(zero)
        return (yield from self._indexed(base, self.y, always))

    # ---- kinds of instructions -----------------------------------------------------------------------
    def _immediate(self, operation):
        operation(self.rd(self._next_byte()))
        yield

    def _read(self, mode, operation):
        address = yield from mode(False)
        operation(self.rd(address))
        yield

    def _write(self, mode, register):
        address = yield from mode(True)
        self.wr(address, getattr(self, register))
        yield

    def _modify(self, mode, operation):
        address = yield from mode(True)
        value = self.rd(address)
        yield
        self.wr(address, value)             # NMOS: the old value is written back first
        yield
        self.wr(address, operation(value))
        yield

    def _implied(self, operation):
        self.rd(self.pc)
        operation()
        yield

    def _accumulator(self, operation):
        self.rd(self.pc)
        self.a = operation(self.a)
        yield

    def _branch(self, flag, wanted):
        offset = self.rd(self._next_byte())
        yield
        if getattr(self, flag) == wanted:
            pc = self.pc
            self.rd(pc)
            yield
            target = pc + offset - (offset << 1 & 0x100) & 0xFFFF
            if (target ^ pc) & 0xFF00:
                self.rd(pc & 0xFF00 | target & 0xFF)
                yield
            self.pc = target

    # ---- stack and jumps -------------------------------------------------------------------------------
    def _push(self, value):
        self.wr(0x100 | self.sp, value)
        self.sp = self.sp - 1 & 0xFF

    def _pull(self):
        self.sp = self.sp + 1 & 0xFF
        return self.rd(0x100 | self.sp)

    def _push_register(self, register):
        self.rd(self.pc)
        yield
        self._push(getattr(self, register))
        yield

    def _pull_register(self, operation):
        self.rd(self.pc)
        yield
        self.rd(0x100 | self.sp)
        yield
        operation(self._pull())
        yield

    def _set_p(self, value):
        self.p = value

    def _jsr(self):
        low = self.rd(self._next_byte())
        yield
        self.rd(0x100 | self.sp)
        yield
        self._push(self.pc >> 8)
        yield
        self._push(self.pc & 0xFF)
        yield
        self.pc = low | self.rd(self.pc) << 8
        yield

    def _rts(self):
        self.rd(self.pc)
        yield
        self.rd(0x100 | self.sp)
        yield
        low = self._pull()
        yield
        address = low | self._pull() << 8
        yield
        self.rd(address)
        self.pc = address + 1 & 0xFFFF
        yield

    def _rti(self):
        self.rd(self.pc)
        yield
        self.rd(0x100 | self.sp)
        yield
        self.p = self._pull()
        yield
        low = self._pull()
        yield
        self.pc = low | self._pull() << 8
        yield

    def _brk(self):
        self.rd(self._next_byte())
        yield
        self._push(self.pc >> 8)
        yield
        self._push(self.pc & 0xFF)
        yield
        self._push(self.p)
        self.i = 1
        yield
        low = self.rd(0xFFFE)
        yield
        self.pc = low | self.rd(0xFFFF) << 8
        yield

    def _jmp(self):
        self.pc = yield from self._absolute(False)

    def _jmp_indirect(self):
        pointer = yield from self._absolute(False)
        low = self.rd(pointer)
        yield
        self.pc = low | self.rd(pointer & 0xFF00 | pointer + 1 & 0xFF) << 8     # no carry into the page
        yield

    # ---- operations --------------------------------------------------------------------------------------
    def _lda(self, value):
        self.a = value
        self._nz(value)

    def _ldx(self, value):
        self.x = value
        self._nz(value)

    def _ldy(self, value):
        self.y = value
        self._nz(value)

    def _ora(self, value):
        self._lda(self.a | value)

    def _and(self, value):
        self._lda(self.a & value)

    def _eor(self, value):
        self._lda(self.a ^ value)

    def _bit(self, value):
        self.n, self.v = value >> 7, value >> 6 & 1
        self.z = 0 if value & self.a else 1

    def _compare(self, register, value):
        difference = register - value
        self.c = 1 if difference >= 0 else 0
        self._nz(difference & 0xFF)

    def _cmp(self, value):
        self._compare(self.a, value)

    def _cpx(self, value):
        self._compare(self.x, value)

    def _cpy(self, value):
        self._compare(self.y, value)

    def _adc(self, value):
        a = self.a
        total = a + value + self.c
        self.z = 0 if total & 0xFF else 1               # NMOS: Z always from the binary sum
        if self.d:
            low = (a & 0x0F) + (value & 0x0F) + self.c
            if low > 9:
                low = (low + 6 & 0x0F) + 0x10
            total = (a & 0xF0) + (value & 0xF0) + low
            self.n = total >> 7 & 1                     # N and V before the upper digit is corrected
            self.v = (~(a ^ value) & (a ^ total)) >> 7 & 1
            if total > 0x9F:
                total += 0x60
        else:
            self.n = total >> 7 & 1
            self.v = (~(a ^ value) & (a ^ total)) >> 7 & 1
        self.c = 1 if total > 0xFF else 0
        self.a = total & 0xFF

    def _sbc(self, value):
        a, borrow = self.a, 1 - self.c
        total = a - value - borrow
        self._nz(total & 0xFF)                          # NMOS: all flags from the binary difference
        self.v = ((a ^ value) & (a ^ total)) >> 7 & 1
        self.c = 1 if total >= 0 else 0
        if self.d:
            low = (a & 0x0F) - (value & 0x0F) - borrow
            high = (a & 0xF0) - (value & 0xF0)
            if low < 0:
                low = (low - 6 & 0x0F) - 0x10
            total = high + low
            if total < 0:
                total -= 0x60
        self.a = total & 0xFF

    def _asl(self, value):
        self.c = value >> 7
        value = value << 1 & 0xFF
        self._nz(value)
        return value

    def _rol(self, value):
        value = value << 1 | self.c
        self.c = value >> 8
        value &= 0xFF
        self._nz(value)
        return value

    def _lsr(self, value):
        self.c = value & 1
        value >>= 1
        self._nz(value)
        return value

    def _ror(self, value):
        value |= self.c << 8
        self.c = value & 1
        value >>= 1
        self._nz(value)
        return value

    def _inc(self, value):
        value = value + 1 & 0xFF
        self._nz(value)
        return value

    def _dec(self, value):
        value = value - 1 & 0xFF
        self._nz(value)
        return value

    def _flag(self, name, value):
        return lambda: setattr(self, name, value)

    def _txs(self):
        self.sp = self.x

    # ---- decoding ----------------------------------------------------------------------------------------
    def _decode_table(self):
        """opcode -> (generator function, arguments ...), None for illegal opcodes."""
        table = [None] * 256
        zp, zpx, zpy, ab = self._zero, self._zero_x, self._zero_y, self._absolute
        abx, aby, izx, izy = self._absolute_x, self._absolute_y, self._indirect_x, self._indirect_y

        # accumulator group: 8 operations x 8 addressing modes
        group = {0x01: izx, 0x05: zp, 0x0D: ab, 0x11: izy, 0x15: zpx, 0x19: aby, 0x1D: abx}
        for base, operation in ((0x00, self._ora), (0x20, self._and), (0x40, self._eor), (0x60, self._adc),
                                (0xA0, self._lda), (0xC0, self._cmp), (0xE0, self._sbc)):
            table[base + 0x09] = (self._immediate, operation)
            for offset, mode in group.items():
                table[base + offset] = (self._read, mode, operation)
        for offset, mode in group.items():
            table[0x80 + offset] = (self._write, mode, 'a')

        # read-modify-write
        for base, operation in ((0x00, self._asl), (0x20, self._rol), (0x40, self._lsr), (0x60, self._ror),
                                (0xC0, self._dec), (0xE0, self._inc)):
            for offset, mode in ((0x06, zp), (0x0E, ab), (0x16, zpx), (0x1E, abx)):
                table[base + offset] = (self._modify, mode, operation)
            if base < 0x80:
                table[base + 0x0A] = (self._accumulator, operation)

        # index registers, BIT
        for code, operation in ((0xA2, self._ldx), (0xA0, self._ldy), (0xE0, self._cpx), (0xC0, self._cpy)):
            table[code] = (self._immediate, operation)
        for code, mode, operation in (
                (0xA6, zp, self._ldx), (0xAE, ab, self._ldx), (0xB6, zpy, self._ldx), (0xBE, aby, self._ldx),
                (0xA4, zp, self._ldy), (0xAC, ab, self._ldy), (0xB4, zpx, self._ldy), (0xBC, abx, self._ldy),
                (0xE4, zp, self._cpx), (0xEC, ab, self._cpx), (0xC4, zp, self._cpy), (0xCC, ab, self._cpy),
                (0x24, zp, self._bit), (0x2C, ab, self._bit)):
            table[code] = (self._read, mode, operation)
        for code, mode, register in ((0x86, zp, 'x'), (0x8E, ab, 'x'), (0x96, zpy, 'x'),
                                     (0x84, zp, 'y'), (0x8C, ab, 'y'), (0x94, zpx, 'y')):
            table[code] = (self._write, mode, register)

        # one-byte instructions
        for code, operation in (
                (0xAA, lambda: self._ldx(self.a)), (0x8A, lambda: self._lda(self.x)),
                (0xA8, lambda: self._ldy(self.a)), (0x98, lambda: self._lda(self.y)),
                (0xBA, lambda: self._ldx(self.sp)), (0x9A, self._txs), (0xEA, lambda: None),
                (0xE8, lambda: self._ldx(self.x + 1 & 0xFF)), (0xCA, lambda: self._ldx(self.x - 1 & 0xFF)),
                (0xC8, lambda: self._ldy(self.y + 1 & 0xFF)), (0x88, lambda: self._ldy(self.y - 1 & 0xFF)),
                (0x18, self._flag('c', 0)), (0x38, self._flag('c', 1)), (0x58, self._flag('i', 0)),
                (0x78, self._flag('i', 1)), (0xB8, self._flag('v', 0)), (0xD8, self._flag('d', 0)),
                (0xF8, self._flag('d', 1))):
            table[code] = (self._implied, operation)

        for number, flag in enumerate('nvcz'):          # BPL BMI BVC BVS BCC BCS BNE BEQ
            table[0x10 + 0x40 * number] = (self._branch, flag, 0)
            table[0x30 + 0x40 * number] = (self._branch, flag, 1)

        table[0x48] = (self._push_register, 'a')
        table[0x08] = (self._push_register, 'p')
        table[0x68] = (self._pull_register, self._lda)
        table[0x28] = (self._pull_register, self._set_p)
        table[0x20] = (self._jsr,)
        table[0x60] = (self._rts,)
        table[0x40] = (self._rti,)
        table[0x00] = (self._brk,)
        table[0x4C] = (self._jmp,)
        table[0x6C] = (self._jmp_indirect,)
        return table
