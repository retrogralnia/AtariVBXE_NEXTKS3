"""SRAM contents for tb_atari_disk: build/sim/rom_110000.bin = BASIC at $110000, AltirraOS XL at $114000,
AltirraOS 400/800 at $119800."""
import os
here = os.path.dirname(os.path.abspath(__file__)); root = os.path.join(here, '..')
src = os.path.join(root, 'sdcard', 'machines', 'AtariXE_VBXE2', 'altirra')
out = bytearray(0xC000)
for name, at in (('atbasic.rom', 0), ('altirraos-xl.rom', 0x4000), ('altirraos-800.rom', 0x9800)):
    data = open(os.path.join(src, name), 'rb').read(); out[at:at + len(data)] = data
os.makedirs(os.path.join(root, 'build', 'sim'), exist_ok=True)
open(os.path.join(root, 'build', 'sim', 'rom_110000.bin'), 'wb').write(out)
