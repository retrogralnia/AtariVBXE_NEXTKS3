"""Two-pass 6502 assembler for the OSD firmware and the Atari boot loader.

Usage: python asm.py source.asm [output.bin [origin [size]]]
Language: see the class Assembler.

SPDX-License-Identifier: GPL-3.0-or-later
"""
import re
import sys

import font

# Addressing modes and the length of an instruction in each of them.
LENGTH = {'imp': 1, 'acc': 1, 'imm': 2, 'zp': 2, 'zpx': 2, 'zpy': 2, 'izx': 2, 'izy': 2, 'rel': 2,
          'abs': 3, 'abx': 3, 'aby': 3, 'ind': 3}

# mnemonic -> {mode: opcode}
OPCODES = {}


def _define(names, first, modes):
    """Defines several mnemonics whose opcodes differ by a constant: `first` maps name -> base opcode."""
    for name in names.split():
        OPCODES[name] = {mode: first[name] + offset for mode, offset in modes.items()}


_define('ORA AND EOR ADC STA LDA CMP SBC',
        dict(ORA=0x00, AND=0x20, EOR=0x40, ADC=0x60, STA=0x80, LDA=0xA0, CMP=0xC0, SBC=0xE0),
        dict(izx=0x01, zp=0x05, imm=0x09, abs=0x0D, izy=0x11, zpx=0x15, aby=0x19, abx=0x1D))
del OPCODES['STA']['imm']
_define('ASL ROL LSR ROR', dict(ASL=0x00, ROL=0x20, LSR=0x40, ROR=0x60),
        dict(zp=0x06, acc=0x0A, abs=0x0E, zpx=0x16, abx=0x1E))
_define('DEC INC', dict(DEC=0xC0, INC=0xE0), dict(zp=0x06, abs=0x0E, zpx=0x16, abx=0x1E))
_define('CPY CPX', dict(CPY=0xC0, CPX=0xE0), dict(imm=0x00, zp=0x04, abs=0x0C))
OPCODES.update(
    LDX=dict(imm=0xA2, zp=0xA6, abs=0xAE, zpy=0xB6, aby=0xBE),
    LDY=dict(imm=0xA0, zp=0xA4, abs=0xAC, zpx=0xB4, abx=0xBC),
    STX=dict(zp=0x86, abs=0x8E, zpy=0x96),
    STY=dict(zp=0x84, abs=0x8C, zpx=0x94),
    BIT=dict(zp=0x24, abs=0x2C),
    JMP=dict(abs=0x4C, ind=0x6C),
    JSR=dict(abs=0x20))
OPCODES.update({name: {'imp': code} for name, code in dict(
    BRK=0x00, PHP=0x08, CLC=0x18, PLP=0x28, SEC=0x38, RTI=0x40, PHA=0x48, CLI=0x58, RTS=0x60, PLA=0x68,
    SEI=0x78, DEY=0x88, TXA=0x8A, TYA=0x98, TXS=0x9A, TAY=0xA8, TAX=0xAA, CLV=0xB8, TSX=0xBA, INY=0xC8,
    DEX=0xCA, CLD=0xD8, INX=0xE8, NOP=0xEA, SED=0xF8).items()})
BRANCHES = dict(BPL=0x10, BMI=0x30, BVC=0x50, BVS=0x70, BCC=0x90, BCS=0xB0, BNE=0xD0, BEQ=0xF0)
OPCODES.update({name: {'rel': code} for name, code in BRANCHES.items()})
# long branches: flipping bit 5 of a branch opcode inverts its condition
LONG = {'J' + name[1:]: BRANCHES[name] ^ 0x20 for name in ('BEQ', 'BNE', 'BCS', 'BCC', 'BMI', 'BPL')}


class AsmError(Exception):
    """Error in the source text; `line` is the line number (from 1)."""

    def __init__(self, line, message):
        # "Zeile N: " is the prefix that fixbr.py looks for
        super().__init__(f'Zeile {line}: {message}')
        self.line = line


class _Bad(Exception):
    """Error without a line number yet."""


class _Unknown(Exception):
    """Expression uses a symbol that has no value (yet)."""


# ---- text level ------------------------------------------------------------------------------------

def _pieces(text):
    """Splits text into quoted parts and single characters: 'x' and "string" are one piece each."""
    pos = 0
    while pos < len(text):
        end = pos + 1
        if text[pos] == "'" and text[pos + 2:pos + 3] == "'":
            end = pos + 3
        elif text[pos] == '"':
            close = text.find('"', pos + 1)
            if close < 0:
                raise _Bad('string without closing quote')
            end = close + 1
        yield text[pos:end]
        pos = end


def _strip_comment(line):
    kept = []
    for piece in _pieces(line):
        if piece == ';':
            break
        kept.append(piece)
    return ''.join(kept).strip()


def _split_commas(text):
    """Splits at the commas outside quotes and parentheses."""
    parts, current, depth = [], '', 0
    for piece in _pieces(text):
        if piece == ',' and depth == 0:
            parts.append(current.strip())
            current = ''
            continue
        depth += (piece == '(') - (piece == ')')
        current += piece
    parts.append(current.strip())
    return parts


# ---- expressions -----------------------------------------------------------------------------------

_TOKEN = re.compile(r"""\s*(?:
    (?P<hex>\$[0-9A-Fa-f]+) | (?P<bin>%[01]+) | (?P<dec>[0-9]+)(?![A-Za-z_]) | (?P<chr>'.') |
    (?P<sym>@[A-Za-z_0-9]+|[A-Za-z_][A-Za-z_0-9]*) | (?P<op><<|>>|[-+*/&|()<>]) )""", re.X)


def _divide(a, b):
    if b == 0:
        raise _Bad('division by zero')
    return a // b


def _shift(a, b, left):
    if not 0 <= b <= 64:
        raise _Bad('bad shift count')
    return a << b if left else a >> b


_LEVELS = (                         # binary operators, weakest first
    {'|': lambda a, b: a | b},
    {'&': lambda a, b: a & b},
    {'<<': lambda a, b: _shift(a, b, True), '>>': lambda a, b: _shift(a, b, False)},
    {'+': lambda a, b: a + b, '-': lambda a, b: a - b},
    {'*': lambda a, b: a * b, '/': _divide},
)


class _Expression:
    """Parsed expression; value(lookup) computes it, lookup(name) gives symbol values."""

    def __init__(self, text, scope):
        self.scope = scope
        self.tokens = []
        pos, text = 0, text.rstrip()
        while pos < len(text):
            m = _TOKEN.match(text, pos)
            if not m:
                raise _Bad(f'bad expression "{text}"')
            self.tokens.append((m.lastgroup, m.group(m.lastgroup)))
            pos = m.end()
        self.tokens.append(('end', ''))
        self.next = 0
        self.tree = self._whole()
        if self._peek() != ('end', ''):
            raise _Bad(f'bad expression "{text}"')

    def _peek(self):
        return self.tokens[self.next]

    def _take(self):
        self.next += 1
        return self.tokens[self.next - 1]

    def _whole(self):
        """[<|>] binary expression; the prefix takes a byte of everything behind it."""
        kind, word = self._peek()
        if kind == 'op' and word in '<>':
            self._take()
            inner = self._whole()
            shift = 8 if word == '>' else 0
            return lambda look: (inner(look) >> shift) & 0xFF
        return self._binary(0)

    def _binary(self, level):
        if level == len(_LEVELS):
            return self._primary()
        left = self._binary(level + 1)
        while self._peek()[0] == 'op' and self._peek()[1] in _LEVELS[level]:
            function = _LEVELS[level][self._take()[1]]
            left = self._node(function, left, self._binary(level + 1))
        return left

    @staticmethod
    def _node(function, left, right):
        return lambda look: function(left(look), right(look))

    def _primary(self):
        kind, word = self._take()
        if kind == 'sym':
            name = self.scope + word if word[0] == '@' else word
            return lambda look: look(name)
        if kind in ('hex', 'bin', 'dec', 'chr'):
            number = {'hex': lambda: int(word[1:], 16), 'bin': lambda: int(word[1:], 2),
                      'dec': lambda: int(word), 'chr': lambda: ord(word[1])}[kind]()
            return lambda look: number
        if word == '-':
            inner = self._primary()
            return lambda look: -inner(look)
        if word == '(':
            inner = self._whole()
            if self._take()[1] != ')':
                raise _Bad('missing )')
            return inner
        raise _Bad('value expected' + (f' before "{word}"' if word else ''))

    def value(self, lookup):
        return self.tree(lookup)


# ---- assembler -------------------------------------------------------------------------------------

_LABEL = re.compile(r'(@[A-Za-z_0-9]+|[A-Za-z_][A-Za-z_0-9]*)\s*:\s*')
_ASSIGN = re.compile(r'(@[A-Za-z_0-9]+|[A-Za-z_][A-Za-z_0-9]*)\s*=\s*(.*)')
_WORD = re.compile(r'(\.?\w+|.)\s*(.*)')


class Assembler:
    """6502 assembler.

    label:  @local:  NAME = expression  ; comment
    .org address      .byte / .asc values, "Latin-1 strings"      .word values
    .scr values, "strings as OSD screen codes"      .fill count, value
    Numbers: $hex %binary decimal 'c'; operators + - * / & | << >> ( ) and - in front of a value;
    < or > in front of an expression takes the low or high byte of all of it.
    JEQ JNE JCS JCC JMI JPL: branches over any distance (5 bytes).

    After assemble(): `sym` = {name: value} (local labels as "label@name"), `end` = highest used address + 1,
    `used` = number of bytes used.
    """

    def __init__(self):
        self.sym = {}
        self.end = self.used = 0

    def assemble(self, text, org=0, size=0x10000):
        """Returns `size` bytes from address `org`, unused bytes are $FF."""
        self.sym = {}
        self._pending = []                  # assignments that need later symbols: (line, name, expression)
        self._jobs = []                     # (line, address, length, function that returns the bytes)
        self._scope = ''
        self._pc = org
        line = 0
        try:
            # pass 1: addresses, sizes, symbols
            for line, source in enumerate(text.split('\n'), 1):
                self._line(line, _strip_comment(source))
            line = self._assign_pending()
            # pass 2: code
            image = bytearray(b'\xFF' * size)
            used = bytearray(size)
            self.end = org
            for line, address, length, code in self._jobs:
                data = code()
                assert len(data) == length
                if not length:
                    continue
                first = address - org
                if first < 0 or first + length > size:
                    raise _Bad(f'address ${address:04X} is outside ${org:04X}-${org + size - 1:04X}')
                if any(used[first:first + length]):
                    raise _Bad(f'address ${address:04X} is used twice')
                image[first:first + length] = data
                used[first:first + length] = b'\1' * length
                self.end = max(self.end, address + length)
            self.used = sum(used)
        except _Bad as e:
            raise AsmError(line, str(e)) from None
        except _Unknown as e:
            raise AsmError(line, f'unknown symbol {e}') from None
        return image

    # -- symbols --
    def _lookup(self, name):
        if name not in self.sym:
            raise _Unknown(name)
        return self.sym[name]

    def _known(self, expression):
        """Value of an expression in pass 1, None if it is not known yet."""
        try:
            return expression.value(self._lookup)
        except _Unknown:
            return None

    def _new_symbol(self, name, value):
        if name in self.sym or any(name == p[1] for p in self._pending):
            raise _Bad(f'symbol {name} defined twice')
        if name.upper() == 'A':
            raise _Bad('A is the accumulator and cannot be a symbol')
        if value is not None:
            self.sym[name] = value

    def _assign_pending(self):
        """Computes the assignments with forward references; returns the line number for errors."""
        line = 0
        while self._pending:
            left = []
            for item in self._pending:
                value = self._known(item[2])
                if value is None:
                    left.append(item)
                else:
                    self.sym[item[1]] = value
            if len(left) == len(self._pending):
                line, name, expression = left[0]
                try:
                    expression.value(self._lookup)
                except _Unknown as e:
                    raise AsmError(line, f'unknown symbol {e} in the value of {name}') from None
            self._pending = left
        return line

    # -- pass 1 --
    def _line(self, number, text):
        while m := _LABEL.match(text):
            name = m.group(1)
            if name[0] == '@':
                name = self._scope + name
            else:
                self._scope = name
            self._new_symbol(name, self._pc)
            text = text[m.end():]
        if not text:
            return
        if m := _ASSIGN.fullmatch(text):
            name = self._scope + m.group(1) if m.group(1)[0] == '@' else m.group(1)
            expression = self._expression(m.group(2))
            value = self._known(expression)
            self._new_symbol(name, value)
            if value is None:
                self._pending.append((number, name, expression))
            return
        word, rest = _WORD.match(text).groups()
        if word[0] == '.':
            length, code = self._directive(word.lower(), rest)
        else:
            length, code = self._instruction(word.upper(), rest)
        if length and not 0 <= self._pc <= 0x10000 - length:
            raise _Bad('address above $FFFF')
        self._jobs.append((number, self._pc, length, code))
        self._pc += length

    def _expression(self, text):
        return _Expression(text, self._scope)

    def _number(self, expression, low, high, what):
        value = expression.value(self._lookup)
        if not low <= value <= high:
            raise _Bad(f'{what} out of range: {value}')
        return value

    def _byte(self, expression):
        return bytes([self._number(expression, -128, 255, 'byte') & 0xFF])

    def _word(self, expression):
        return (self._number(expression, -32768, 65535, 'word') & 0xFFFF).to_bytes(2, 'little')

    def _directive(self, name, rest):
        if name == '.org':
            address = self._known(self._expression(rest))
            if address is None or not 0 <= address <= 0x10000:
                raise _Bad('.org needs a known address')
            self._pc = address
            return 0, bytes
        if name == '.fill':
            args = [self._expression(a) for a in _split_commas(rest)]
            count = self._known(args[0])
            if len(args) != 2 or count is None or count < 0:
                raise _Bad('.fill needs a known count and a value')
            return count, lambda: self._byte(args[1]) * count
        if name == '.word':
            words = [self._expression(a) for a in _split_commas(rest)]
            return 2 * len(words), lambda: b''.join(self._word(w) for w in words)
        if name in ('.byte', '.asc', '.scr'):
            items = [self._item(a, name == '.scr') for a in _split_commas(rest)]
            length = sum(len(i) if isinstance(i, bytes) else 1 for i in items)
            return length, lambda: b''.join(i if isinstance(i, bytes) else self._byte(i) for i in items)
        raise _Bad(f'unknown directive {name}')

    def _item(self, text, screen):
        """One argument of .byte / .scr: the bytes of a string or an expression."""
        if text[:1] != '"':
            return self._expression(text)
        if len(text) < 2 or text.find('"', 1) != len(text) - 1:
            raise _Bad(f'bad string {text}')
        if screen:
            return font.text(text[1:-1])
        try:
            return text[1:-1].encode('latin-1')
        except UnicodeEncodeError:
            raise _Bad('string has characters outside Latin-1') from None

    # -- instructions --
    def _instruction(self, name, rest):
        if name in LONG:
            target = self._expression(rest)
            return 5, lambda: bytes([LONG[name], 3, OPCODES['JMP']['abs']]) + self._word(target)
        if name not in OPCODES:
            raise _Bad(f'unknown instruction {name}')
        codes = OPCODES[name]
        if 'rel' in codes:
            target, here = self._expression(rest), self._pc
            return 2, lambda: bytes([codes['rel'], self._distance(target, here)])
        mode, text = self._operand(rest)
        if mode is None:                    # no operand
            mode = 'acc' if 'acc' in codes else 'imp'
        operand = self._expression(text) if mode not in ('acc', 'imp') else None
        if mode in ('abs', 'abx', 'aby'):   # is there a shorter zero page form?
            short = 'zp' + mode[2:].replace('s', '')
            value = self._known(operand)
            if short in codes and (mode not in codes or value is not None and 0 <= value < 0x100):
                mode = short
        if mode not in codes:
            raise _Bad(f'{name} does not have this addressing mode')
        opcode = bytes([codes[mode]])
        if mode in ('acc', 'imp'):
            return 1, lambda: opcode
        if mode == 'imm':
            return 2, lambda: opcode + self._byte(operand)
        if LENGTH[mode] == 2:
            return 2, lambda: opcode + bytes([self._number(operand, 0, 255, 'zero page address')])
        return 3, lambda: opcode + self._word(operand)

    @staticmethod
    def _operand(text):
        """Finds the addressing mode: (mode, expression text). Zero page is not decided here."""
        if not text:
            return None, ''
        if text.upper() == 'A':
            return 'acc', ''
        if text[0] == '#':
            return 'imm', text[1:]
        parts = _split_commas(text)
        index = parts[1].upper() if len(parts) == 2 else ''
        if len(parts) > 2 or (len(parts) == 2 and index not in ('X', 'Y')):
            raise _Bad(f'bad operand "{text}"')
        base = parts[0]
        if base[:1] == '(' and _closing(base) == len(base) - 1:
            inner = _split_commas(base[1:-1])
            if len(inner) == 2 and inner[1].upper() == 'X' and not index:
                return 'izx', inner[0]
            if len(inner) == 1 and index != 'X':
                return ('izy' if index else 'ind'), inner[0]
            raise _Bad(f'bad operand "{text}"')
        return {'': 'abs', 'X': 'abx', 'Y': 'aby'}[index], base

    def _distance(self, target, here):
        offset = target.value(self._lookup) - (here + 2)
        if not -128 <= offset <= 127:
            # text expected by fixbr.py
            raise _Bad(f'Sprung zu weit (branch out of range: {offset})')
        return offset & 0xFF


def _closing(text):
    """Index of the ) that closes the ( at the start of text, -1 if there is none."""
    depth = pos = 0
    for piece in _pieces(text):
        depth += (piece == '(') - (piece == ')')
        if depth == 0:
            return pos
        pos += len(piece)
    return -1


def main(args):
    if not args:
        print(__doc__)
        return 2
    org = int(args[2].lstrip('$'), 16) if len(args) > 2 else 0
    size = int(args[3].lstrip('$'), 16) if len(args) > 3 else 0x10000 - org
    assembler = Assembler()
    try:
        with open(args[0], encoding='utf-8') as f:
            image = assembler.assemble(f.read(), org, size)
    except AsmError as e:
        print(f'{args[0]}: {e}', file=sys.stderr)
        return 1
    if len(args) > 1:
        with open(args[1], 'wb') as f:
            f.write(image)
    print(f'{args[0]}: ok, used up to ${assembler.end:04X}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
