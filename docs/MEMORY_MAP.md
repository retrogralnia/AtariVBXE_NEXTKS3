# Memory map (4 MB SRAM, IS61WV204816BLL-10, 2M x 16)

The SRAM is shared by time division (`rtl/platform/sram_tdm.vhd`): every clk_sys
period (35.26 ns) has one slot for the Atari/OSD and one slot for VBXE.

## Physical byte addresses

| Address           | Size    | Content                              | Atari core address ("SDRAM") |
|-------------------|---------|--------------------------------------|------------------------------|
| 000000-10FFFF     | 1088 KB | Atari RAM (64K + extended banks)     | 000000-10FFFF                |
| 110000-111FFF     | 8 KB    | BASIC                                | 700000                       |
| 112000-113FFF     | 8 KB    | PBI ROM                              | 702000                       |
| 114000-117FFF     | 16 KB   | XL/XE OS                             | 704000                       |
| 118000-11FFFF     | 32 KB   | 400/800 OS (10 KB at 119800 = D800-FFFF) | 708000                   |
| 120000-13FFFF     | 128 KB  | freezer RAM                          | 480000                       |
| 140000-14FFFF     | 64 KB   | freezer ROM                          | 4A0000                       |
| 150000-15FFFF     | 64 KB   | PokeyMax sample RAM                  | 780000                       |
| 160000-17FFFF     | 128 KB  | SID data                             | 7A0000                       |
| 180000-1FFFFF     | 512 KB  | VBXE VRAM (VBXE port only)           | -                            |
| 200000-2FFFFF     | 1 MB    | cartridge 1                          | 800000                       |
| 300000-3BFFFF     | 4x192KB | disk images D1-D4 (whole ATR file)   | OSD only                     |
| 3C0000-3FFFFF     | 256 KB  | cartridge 2 or CAS file (OSD)        | 900000                       |

Disk slot d (0..3) starts at `300000 + d * 30000h`. An image larger than 192 KB (ATR, or XEX
+ 400 bytes of header and loader) continues into the slots of the following drives (D1 up to
768 KB); those drives are ejected, and loading one of them ejects the big image (drive table
byte 12 = slots used). An image of more than 768 KB (D1 only, up to 2 MB) starts at `200000` instead
(drive table byte 13 = 20h) and covers cartridge 1, all disk slots and the CAS file, which are ejected;
loading one of them later ejects the image. The 16-byte ATR header is kept,
sector n is at `+16 + (n-1)*128` (128-byte sectors and sectors 1-3 of DD images) or
`+16 + 384 + (n-4)*256` (256-byte sectors).

At power-on the OSD processor copies AltirraOS XL (16 KB) to 114000, Altirra BASIC
(8 KB) to 110000 and AltirraOS 400/800 (10 KB) to 119800 from the built-in boot ROM
(48 KB: XL OS at 0000, BASIC at 4000, 400/800 OS at 6000), reads `SD:/ATARI/SETUP.CFG`,
replaces the ROMs named there by the files from `SD:/ATARI/ROMS`, then releases the Atari.

## OSD processor (6502, clk_sys/4)

| Address     | Content                                    |
|-------------|--------------------------------------------|
| 0000-0FFF   | RAM 4 KB (zero page, stack, drive table 0400) |
| 1000-11FF   | OSD screen 32x16                           |
| 2000-3FFF   | RAM 8 KB (sector buffer, file table 2200)  |
| 8000-FFFF   | firmware ROM 32 KB (tools/osd/osd_a8.asm)  |
| D000-D0FF   | I/O, see the header of rtl/osd/osd_a8.vhd  |
