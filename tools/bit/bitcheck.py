"""Checks Xilinx .bit files for the ZX Spectrum Next Issue 5: header, configuration packets.

Usage: python bitcheck.py file.bit...          exit code 1 if there is a problem
Packet format: Xilinx UG470, chapter 5.

SPDX-License-Identifier: GPL-3.0-or-later
"""
import re
import sys

MAGIC = bytes.fromhex('00090FF00FF00FF00FF0000001')
SYNC = bytes.fromhex('AA995566')
HEADER_READ = 256                   # the Next firmware reads this much of the file to find the header
SYNC_LIMIT = 512
FIELD_LIMIT = {'a': 80, 'c': 11, 'd': 9}        # bytes with the terminating zero
PART = '7a35tcsg324'
IDCODE = 0x0362D093                 # XC7A35T
IDCODE_MASK = 0x0FFFFFFF            # without the version
SPI_4BYTE = {0x13, 0x0C, 0x3C, 0x6C}            # read opcodes with 32 bit address
REG_CMD, REG_IDCODE, REG_BSPI = 0x04, 0x0C, 0x1F
CMD_DESYNC = 0x0D


class BitError(Exception):
    """The file cannot be read as a .bit file."""


def parse_header(data):
    """Returns ({'a': bytes, 'b': ..., 'c': ..., 'd': ...}, start, length) of the bitstream.
    The fields still have their terminating zero."""
    if not data.startswith(MAGIC):
        raise BitError('not a .bit file (wrong first bytes)')
    pos = len(MAGIC)
    fields = {}
    for letter in 'abcd':
        if data[pos:pos + 1] != letter.encode():
            raise BitError(f'header field {letter} is missing')
        size = int.from_bytes(data[pos + 1:pos + 3], 'big')
        fields[letter] = data[pos + 3:pos + 3 + size]
        if len(fields[letter]) != size:
            raise BitError('file ends in the header')
        pos += 3 + size
    if data[pos:pos + 1] != b'e' or len(data) < pos + 5:
        raise BitError('header field e is missing')
    return fields, pos + 5, int.from_bytes(data[pos + 1:pos + 5], 'big')


def register_writes(stream):
    """Yields (register, [words]) for all register writes of a bitstream; long data (frames) is left out."""
    pos = stream.find(SYNC)
    while pos >= 0:
        pos += 4
        register, write, synced = None, False, True
        while synced and pos + 4 <= len(stream):
            header = int.from_bytes(stream[pos:pos + 4], 'big')
            pos += 4
            kind = header >> 29
            if kind == 1:
                write = header >> 27 & 3 == 2
                register = header >> 13 & 0x1F
                count = header & 0x7FF
            elif kind == 2 and register is not None:
                count = header & 0x07FFFFFF
            elif header in (0, 0xFFFFFFFF):             # padding
                continue
            else:
                raise BitError(f'unknown packet {header:08X} at bitstream offset {pos - 4}')
            if kind == 2 and not header >> 27 & 3 == 2:
                write = False
            if pos + 4 * count > len(stream):
                raise BitError('bitstream ends inside a packet')
            if write and 0 < count <= 16:
                words = [int.from_bytes(stream[p:p + 4], 'big') for p in range(pos, pos + 4 * count, 4)]
                yield register, words
                if register == REG_CMD and words[-1] == CMD_DESYNC:
                    synced = False
            pos += 4 * count
        pos = stream.find(SYNC, pos)


def check(data):
    """Returns (information lines, problem lines)."""
    info, problems = [], []
    try:
        fields, start, length = parse_header(data)
    except BitError as e:
        return info, [str(e)]
    text = {}
    for letter, raw in fields.items():
        if raw[-1:] != b'\0' or b'\0' in raw[:-1]:
            problems.append(f'field {letter} is not one zero-terminated text')
        text[letter] = raw.rstrip(b'\0').decode('latin-1')
        if len(raw) > FIELD_LIMIT.get(letter, HEADER_READ):
            problems.append(f'field {letter} has {len(raw)} bytes, the Next allows {FIELD_LIMIT[letter]}'
                            if letter in FIELD_LIMIT else f'field {letter} is too long')
    info.append('header: ' + ', '.join(text[k] for k in 'abcd'))
    if text['b'] != PART:
        problems.append(f'part {text["b"]}, expected {PART}')
    if not re.fullmatch(r'\d{4}/\d\d/\d\d', text['c']):
        problems.append(f'date "{text["c"]}" is not yyyy/mm/dd')
    if not re.fullmatch(r'\d\d:\d\d:\d\d', text['d']):
        problems.append(f'time "{text["d"]}" is not hh:mm:ss')
    if start > HEADER_READ:
        problems.append(f'header has {start} bytes, the Next reads only {HEADER_READ}')

    stream = data[start:]
    info.append(f'bitstream: {length} bytes')
    if length != len(stream):
        problems.append(f'length field {length}, but {len(stream)} bytes follow')
    if length % 4:
        problems.append('bitstream length is not a multiple of 4')
    sync = data.find(SYNC, start)
    if sync < 0:
        return info, problems + ['no sync word']
    info.append(f'sync word at {sync}')
    if sync + 4 > SYNC_LIMIT:
        problems.append(f'sync word at {sync}, must be within the first {SYNC_LIMIT} bytes')

    ids, opcodes = set(), []
    try:
        for register, words in register_writes(stream):
            if register == REG_IDCODE:
                ids.add(words[-1])
            elif register == REG_BSPI:
                opcodes.append(words[-1] & 0xFF)
    except BitError as e:
        problems.append(str(e))
    info.append('IDCODE: ' + (', '.join(f'{i:08X}' for i in sorted(ids)) or 'none'))
    if not ids:
        problems.append('no IDCODE in the bitstream')
    for i in ids:
        if (i ^ IDCODE) & IDCODE_MASK:
            problems.append(f'IDCODE {i:08X}, expected {IDCODE:08X} (XC7A35T)')
    info.append('SPI read opcode: ' + (', '.join(f'{o:02X}' for o in opcodes) or 'not set'))
    if not opcodes or any(o not in SPI_4BYTE for o in opcodes):
        problems.append('SPI flash is not read with 4-byte addresses (BSPI register)')
    return info, problems


def main(names):
    if not names:
        print(__doc__)
        return 2
    failed = False
    for name in names:
        try:
            with open(name, 'rb') as f:
                info, problems = check(f.read())
        except OSError as e:
            info, problems = [], [str(e)]
        print(f'{name}: {"PROBLEM" if problems else "ok"}')
        for line in info:
            print('  ' + line)
        for line in problems:
            print('  PROBLEM: ' + line)
        failed |= bool(problems)
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
