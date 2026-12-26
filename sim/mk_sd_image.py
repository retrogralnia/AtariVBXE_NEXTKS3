"""Writes a small FAT32 image with /ATARI/GAME.ATR for sim/tb_osd_boot.vhd.   python sim/mk_sd_image.py FILE
SPDX-License-Identifier: GPL-3.0-or-later"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'tools', 'osd'))
from sdmodel import make_fat32

atr = bytes([0x96, 0x02]) + (40 * 8).to_bytes(2, "little") + bytes([128, 0]) + bytes(10)
atr += bytes((i // 128 * 7 + i) & 0xFF for i in range(40 * 128))
os.makedirs(os.path.dirname(os.path.abspath(sys.argv[1])), exist_ok=True)
with open(sys.argv[1], 'wb') as f:
    f.write(make_fat32({'GAME.ATR': atr}, subdir='ATARI', total_mb=64))
