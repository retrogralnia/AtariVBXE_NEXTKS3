"""Gives a .bit file a short header that the ZX Spectrum Next accepts; the bitstream is not changed.

Usage: python bitfix.py in.bit out.bit NAME     NAME: 1-40 printable ASCII characters, no spaces

SPDX-License-Identifier: GPL-3.0-or-later
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bitcheck import MAGIC, BitError, parse_header


def fix(data, name):
    """Returns the file contents with a new header; part, date and time are kept."""
    if not re.fullmatch(r'[!-~]{1,40}', name):
        raise BitError('NAME must be 1-40 printable ASCII characters without spaces')
    fields, start, length = parse_header(data)
    stream = data[start:start + length]
    if len(stream) != length:
        raise BitError(f'file too short: {len(stream)} of {length} bitstream bytes')
    fields['a'] = f'{name};UserID=0XFFFFFFFF'.encode('ascii') + b'\0'
    header = MAGIC
    for letter in 'abcd':
        header += letter.encode() + len(fields[letter]).to_bytes(2, 'big') + fields[letter]
    return header + b'e' + length.to_bytes(4, 'big') + stream


def main(args):
    if len(args) != 3:
        print(__doc__)
        return 2
    try:
        with open(args[0], 'rb') as f:
            data = fix(f.read(), args[2])
        with open(args[1], 'wb') as f:
            f.write(data)
    except (BitError, OSError) as e:
        print(f'bitfix: {e}', file=sys.stderr)
        return 1
    print(f'{args[1]}: {len(data)} bytes')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
