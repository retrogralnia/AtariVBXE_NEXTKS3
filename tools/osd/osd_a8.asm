; Atari XL/XE + VBXE for the ZX Spectrum Next - firmware of the system controller (osd_a8, CPU cpu_65xx)
; SPDX-License-Identifier: GPL-3.0-or-later
;
; Does the work of the ARM side of the MiSTer: menu, SD card with FAT32, loading of disk, cartridge,
; cassette and ROM files into the SRAM, disk drives D1-D4 on the SIO bus, settings file.
; Hardware registers: rtl/osd/osd_a8.vhd. SRAM map: docs/MEMORY_MAP.md.

; ---- hardware registers ----
KEYS    = $D000         ; 8 rows ZX matrix, bit c = column c pressed
JOYL    = $D008
JOYR    = $D009
BTN     = $D00A         ; bit0 DRIVE, bit1 NMI, bit2 RESET button / F10 (cold start), bit3 pad START
PS2A    = $D00B         ; 0 up 1 down 2 left 3 right 4 enter 5 esc 6 space 7 F12
CTRL    = $D010         ; 0 OSD, 1 Atari reset, 2 swap joy, 3 to Next, 4 scanlines, 5 pause, 6 warm reset
CFG0    = $D011         ; 2:0 RAM, 3 OS800, 4 OS800 16K, 5 PBI, 6 XEX, 7 freezer
FRAME   = $D012
CFG1    = $D013         ; 1:0 VBXE, 2 FX1.27, 3 turbo, 4 stereo, 5 OPTION, 6 START, 7 SPACE
SPEED   = $D014
CART1   = $D015
CFG2    = $D017
SPID    = $D018
SPIC    = $D019
SPICRC  = $D01A         ; W: CRC16 of the received bits := 0, R: low byte, $D01B high byte
SRA0    = $D020
SRA1    = $D021
SRA2    = $D022
SRD     = $D023
SRR     = $D024
SRS     = $D025
BRA0    = $D028
BRA1    = $D029
BRD     = $D02B
SIOTX   = $D040         ; sio_handler reg 0: transmit (W)
SIOTS   = $D041         ; reg 1: tx status (R: low = count, $D060 bit1 full, bit0 empty)
SIORX   = $D042         ; reg 2: fetch received entry (R: low = data, $D060 = command count)
SIORS   = $D043         ; reg 3: rx status (R: low = count)
SIODIV  = $D044         ; reg 4: divisor (W), measured bit time of the last byte received (R)
SIOHI   = $D060         ; high byte of the last result
TAPEW   = $D030         ; cassette word, 4 bytes (31:1 duration in clk_sys cycles, 0 level), $D033 pushes
DRVSND  = $D035         ; W drive sound: bits 6:0 head steps 0..40, bit 7 back to track 0
SIOFAST = $D036         ; W POKEY divisor that replaces $28 (19200 baud) on the Atari side, 0 = off
TAPEC   = $D034         ; W bit0 tape FIFO reset; R bit0 FIFO empty, bit1 full, bit2 motor on

; ---- memory ----
SCR     = $1000
BUF     = $0200
DRV     = $0400         ; 4 x 16 bytes: 0 flags (bit0 loaded), 1 sector size (0 = 128, 1 = 256),
                        ; 2/3 sectors, 4..11 name (screen codes), 12 SRAM slots used (image > 192K:
                        ; drive d uses slots d, d+1, ...; the drives behind it are ejected),
                        ; 13 start of the image in the SRAM (bits 21:16) if it is not the slot of the drive:
                        ; $20 = D1 with more than 768K, over the cartridge, all slots and the tape
CNAME   = $0440         ; 8 bytes name of the cartridge
TNAME   = $0448         ; 8 bytes name of the cassette
SBUF    = $0500         ; SIO data frame (up to 257 bytes)
TAB     = $2200
MAXF    = 240
NITEMS  = 23
CFGBUF  = $0800         ; 512 bytes: first sector of SETUP.CFG
ROMN    = $0A00         ; 3 x 16 bytes: 8.3 name of the ROM file per slot (0 OS XL, 1 OS 800, 2 BASIC), 0 = built-in
KEYB    = $0A30         ; 16 bytes key of a SETUP.CFG line
VALB    = $0E80         ; 128 bytes value
FENT    = $0A60         ; 32 bytes entry (file table format) of a file found by findin
atdir   = $0A80         ; 4 bytes cluster of /ATARI (or the root)
rdir    = $0A84         ; 4 bytes cluster of /ATARI/ROMS (or /ATARI)
cfgcl   = $0A88         ; 4 bytes cluster of SETUP.CFG
cfgok   = $0AA5         ; SETUP.CFG present (>= 512 bytes): settings are written back
cfgmiss = $0AA6         ; SETUP.CFG missing: create it when saving
dsave   = $0AA8         ; 4 bytes saved directory cluster (romdir)
NAME11  = $0B54         ; 11 bytes 8.3 name (path resolution)
SPAN    = $0B60         ; 3 bytes size of the disk image in SRAM (ATR, XEX + 400)
sdcard  = $0B63         ; menu SD CARD: 0 = card 1, 1 = card 2 (disk, cartridge, tape lists)
rdr1    = $0B64         ; last read: R1 of CMD17 ($FF = no answer)
rdtk    = $0B65         ; last read: last byte while waiting for the data token (0 = not reached)
ROMC    = $0B66         ; 3 bytes card of the ROM file per slot (0 card 1, 1 card 2)
DGI     = $0B9F         ; diagnosis of the last failed read: index into DGB
DGB     = $0BA0         ; 24 bytes: per retry R1, init result (0 ok, $80 + step failed), last init R1
lastok  = $0BB8         ; 4 bytes LBA of the last good read
D8I     = $0BBE         ; index into D8B
D8B     = $0BC0         ; 3 bytes: CMD8 R1 of each re-initialisation (rdsec)
wrlock  = $0BC3         ; 1: card in doubt (read retried, CRC error, mount failed) -> no writes until power-off
CFGSIG  = $0BC8         ; 16 bytes: start of SETUP.CFG as read at power-up (checked before writing)
FDLBA   = $0BD8         ; 4 bytes directory sector of the entry found by findin (file)
FDPTR   = $0BDC         ; 2 bytes pointer to that entry in BUF
CFDLBA  = $0BDE         ; 4 bytes directory sector of SETUP.CFG (short file: size set to 512 on saving)
CFDOFF  = $0BE2         ; 2 bytes pointer to the entry in BUF
cfgfix  = $0BE4         ; 1: SETUP.CFG shorter than 512 bytes, the directory size is set when saving
TRK     = $0BE5         ; 4 bytes track of the head per drive (drive sound)
sptrk   = $0BE9         ; sectors per track
dspd    = $0BEA         ; menu DISK SPEED: 0 = 1X, 1 = 2X, 2 = 3X
sdiv    = $0BEB         ; divisor in SIODIV
barl    = $0BEC         ; progress bar: sectors per block
CATPATH = $0C00         ; 4 x 64 bytes path of the list directory ("/ATARI/GAMES", "" = default)
                        ; list key catk: 0 disks, 1 cartridges, 2 cassettes, 3 ROMs (card 1),
                        ; 4..7 the same on card 2
CATP2   = $0F00         ; 4 x 64 bytes paths of catk 4..7 (card 2)
CATCL   = $0B70         ; 8 x 4 bytes directory cluster per catk, 0 = default
CATSEL  = $0B90         ; 8 bytes cursor per catk
ROMP    = $0D00         ; 3 x 64 bytes directory of the ROM file per slot ("" = /ATARI/ROMS, then /ATARI)
ROML    = $0E00         ; 3 x 32 bytes display (long) name of the ROM file per slot
FLFN    = $0E60         ; 32 bytes display name of the file found by findin
LFNTAB  = $4000         ; 240 x 32: display name of file table entry n (long name or NAME.EXT, 0-terminated)
IDX     = $5E00         ; 240 bytes: list position -> file table entry (sorted)
N8      = $5F30         ; 8 bytes start of the display name (screen codes) for the menu
CASBASE = $3C           ; CAS file in the SRAM at $3C0000 (max 256K)

; ---- zero page (shared variables; $02-$0F and everything after the last one: see package C) ----
scmd    = $10           ; 5 bytes command frame
clus    = $15           ; 4 bytes
dirc    = $19           ; 4 bytes cluster of the listed directory
fsize   = $1D           ; 4 bytes size of the selected file
lba     = $21           ; 4 bytes
rootc   = $25           ; 4 bytes
t32     = $29           ; 4 bytes
tbit    = $2D           ; 4 bytes bit time in cycles
tcnt    = $31           ; 4 bytes duration in cycles
ttype   = $35           ; 4 bytes chunk type
tw      = $39           ; 4 bytes word for the FIFO
sa0     = $3D           ; 3 bytes SRAM address
tend    = $40           ; 3 bytes file length
tptr    = $43           ; 3 bytes read position in the CAS file
dst     = $46           ; 2 bytes
jvec    = $48           ; 2 bytes jump vector (tables)
lp      = $4A           ; 2 bytes display name pointer
lq      = $4C           ; 2 bytes second display name pointer (sort)
mA      = $4E           ; 2 bytes multiplier / divisor
mB      = $50           ; 2 bytes multiplicand
mR      = $52           ; 2 bytes division remainder
p3      = $54           ; 2 bytes name pointer (findin), text pointer (SETUP.CFG)
pathp   = $56           ; 2 bytes pointer to CATPATH[cat]
ptr     = $58           ; 2 bytes
ptr2    = $5A           ; 2 bytes
sdp     = $5C           ; 2 bytes pointer drive table entry
ssec    = $5E           ; 2 bytes sector number
taux    = $60           ; 2 bytes chunk aux (baud / gap ms)
tlen    = $62           ; 2 bytes rest of the chunk
bootk   = $64           ; boot keys: CFG1 bits 5 OPTION, 6 START, 7 SPACE
btn_prev= $65           ; 1 byte
cart_sh = $66           ; 1 byte
cat     = $67           ; file list kind (see CATCL)
catk    = $68           ; list key (see CATPATH)
cfg0_sh = $69           ; 1 byte
cfg1_sh = $6A           ; 1 byte
cfg2_sh = $6B           ; 1 byte
cfgchg  = $6C           ; settings changed -> write SETUP.CFG when the menu closes
col     = $6D           ; 1 byte
confirm = $6E           ; 1 byte
ctrl_sh = $6F           ; 1 byte
cy      = $70           ; saved Y (cput)
dirty   = $71           ; settings changed -> cold start when the menu closes
errc    = $72           ; 1 byte
fsel    = $73           ; 1 byte
ftop    = $74           ; 1 byte
ftype   = $75           ; 0..3 drive D1..D4, 4 cartridge
inp_prev= $76           ; 1 byte
keepsel = $77           ; restore the cursor after the scan
kidx    = $78           ; key index
lastfr  = $79           ; 1 byte
lfi     = $7A           ; name write index
lfnok   = $7B           ; long name collected for the next 8.3 entry
lfx     = $7C           ; saved X / Y
nfiles  = $7D           ; 1 byte
optfr   = $7E           ; frames left with the boot keys held (XEX / cassette boot)
pchg    = $7F           ; directory of the list changed
pi      = $80           ; path index
ps2_prev= $81           ; 1 byte
row     = $82           ; 1 byte
rslot   = $83           ; ROM slot 0 OS XL, 1 OS 400/800, 2 BASIC
sb      = $84           ; sort: entry compared with
sbd     = $85           ; sort: its directory flag
sbyte   = $86           ; 1 byte
sc      = $87           ; sort: character
scnt    = $88           ; bytes of the frame received
sdok    = $89           ; 1 byte
sdrv    = $8A           ; drive 0..3
sdsel   = $8B           ; 1 byte
sel     = $8C           ; 1 byte
si      = $8D           ; sort: position being inserted
sj      = $8E           ; sort: free position
skey    = $8F           ; sort: entry being inserted
slast   = $90           ; command count of the last entry
slen    = $91           ; data length: 0 = 256, $80 = 128
spd_sh  = $92           ; 1 byte
ssum    = $93           ; checksum
stmo    = $94           ; timeout frame
syssel  = $95           ; card with SETUP.CFG and the ROM files (found at power-up)
tbn     = $96           ; bit index 0..9, $FF = next byte
tbyte   = $97           ; byte being sent
tflv    = $98           ; fsk level
tins    = $99           ; cassette inserted
tl      = $9A           ; level of the word
tmp     = $9B           ; 1 byte
tmp2    = $9C           ; 1 byte
tready  = $9D           ; tw holds the next word
tspd    = $9E           ; tape speed: shift 0..2 (1x, 2x, 4x)
tst     = $9F           ; 0 chunk header, 1 data gap, 2 data bytes, 3 fsk, 4 end, 5 start marker
want    = $A0           ; SD card to try first (sdsel value: 0 card 1 / CS0, 4 card 2 / CS1)

        .org $8000
; ============================================================================
reset:  SEI
        CLD
        LDX #$FF
        TXS
        LDA #0
        LDX #$02
@z:     STA $00,X
        INX
        BNE @z
        LDX #0
@z2:    STA DRV,X               ; drive table, cartridge name
        STA ROMN,X              ; ROM names, config variables
        STA $0B00,X
        STA CATPATH,X           ; list directories
        STA CATP2,X
        STA ROMP,X              ; ROM directories, long names, value buffer
        STA ROML,X
        INX
        BNE @z2
        STA SPIC
        LDA #$02                ; Atari in reset during the boot ROM copy
        STA ctrl_sh
        STA CTRL
        LDA #$01                ; 128K
        STA cfg0_sh
        LDA #$11                ; stereo, VBXE at $D640, BASIC on
        STA cfg1_sh
        LDA #0
        STA cfg2_sh
        STA cart_sh
        LDA #1                  ; menu cursor on D1 (item 0 = COLD START)
        STA sel
        LDA #1                  ; CPU speed 1x (one-hot: 1, 2, 4, 8, 16)
        STA spd_sh
        JSR wrcfg
        JSR cls
        JSR copyrom             ; Altirra OS + BASIC -> SRAM
        JSR clrram              ; SRAM may hold an old session: force a cold start
        JSR cfginit             ; SD card: SETUP.CFG, OS / BASIC files
        JSR wrcfg
        LDA #93                 ; SIO 19200 baud (POKEY divisor 40: 2 * (40 + 7) - 1)
        STA SIODIV
        STA sdiv
        JSR sio_flush
        LDA #0                  ; tape FIFO out of reset
        STA TAPEC
        LDA BTN
        STA btn_prev
        LDA PS2A
        STA ps2_prev
        LDA ctrl_sh             ; Atari runs
        AND #$FD
        STA ctrl_sh
        STA CTRL

; ---- main loop: SIO service, menu hot keys --------------------------------------
main:   JSR sio_poll
        JSR tape_poll
        LDA FRAME
        CMP lastfr
        BEQ main
        STA lastfr
        LDA optfr               ; end of the boot key hold (XEX / cassette)
        BEQ @op
        DEC optfr
        BNE @op
        JSR wrcfg
@op:    ; DRIVE button released or F12 pressed -> menu
        LDA BTN
        TAX
        EOR btn_prev
        AND btn_prev
        STX btn_prev
        STA tmp
        AND #$09                ; DRIVE or pad START released
        BNE @menu
        LDA tmp
        AND #$02                ; NMI button -> RESET key (warm start)
        BEQ @nw
        JSR warmrst
@nw:    LDA tmp
        AND #$04                ; RESET button / F10 released -> cold start
        BEQ @nn
        JSR coldrst
@nn:    LDA PS2A
        TAX
        EOR ps2_prev
        AND PS2A                ; newly pressed
        STX ps2_prev
        AND #$80
        BEQ main
@menu:  JSR menu
        JMP main

; ---- settings -> hardware -------------------------------------------------------
wrcfg:  LDA cfg0_sh
        STA CFG0
        LDA cfg1_sh
        STA CFG1
        LDA cfg2_sh
        STA CFG2
        LDA spd_sh
        STA SPEED
        LDA cart_sh
        STA CART1
dspwr:  LDX dspd
        LDA dsdiv,X
        STA SIOFAST
        RTS
dsdiv:  .byte 0, 16, 8          ; POKEY divisor per DISK SPEED, also the answer to command $3F

; cold start: hold the Atari in reset and clear its 64K base RAM, otherwise
; AltirraOS finds its power-up bytes ($033D-$033F) and only does a warm start
; (no disk boot). On the MiSTer the ARM side does this.
coldrst:LDA ctrl_sh
        ORA #$02
        STA CTRL
        JSR clrram
        LDA optfr               ; XEX / cassette boot: hold the boot keys for this start
        BEQ @no
        LDA cfg1_sh
        ORA bootk
        STA CFG1
@no:    JSR waitfr
        LDA ctrl_sh
        AND #$FD
        STA ctrl_sh
        STA CTRL
        JMP sio_flush

warmrst:LDA ctrl_sh
        ORA #$40
        STA CTRL
        JSR wait2
        LDA ctrl_sh
        STA CTRL
        RTS

; clrram: SRAM $000000-$00FFFF = 0 (Atari base RAM)
clrram: LDA #0
        TAX
        TAY
        JSR setsa
@p:     LDA #0
        JSR srw
        INY
        BNE @p
        DEX
        BNE @p
        RTS

wait2:  JSR waitfr
waitfr: LDA FRAME
@w:     CMP FRAME
        BEQ @w
        RTS

; ---- boot ROM (AltirraOS XL 16K, Altirra BASIC 8K, AltirraOS 400/800 10K) -> SRAM ----
copyrom:LDA #2
        STA rslot
@l:     JSR romslot
        DEC rslot
        BPL @l
        RTS

; romslot: built-in ROM of slot rslot -> SRAM
romslot:LDX rslot
        LDA #0
        STA BRA0
        LDA rs_bo,X
        STA BRA1
        LDA rs_pg,X
        STA tmp2
        LDY #0
        LDA rs_mid,X
        TAX
        LDA #$11
        JSR setsa
        LDX tmp2
@cp:    LDY #0
@b:     LDA BRD
        JSR srw
        INY
        BNE @b
        DEX
        BNE @cp
        RTS
; per slot: SRAM address bits 15:8 ($11xx00), boot ROM offset (high), pages, file size (high byte)
rs_mid: .byte $40, $98, $00
rs_bo:  .byte $00, $60, $40
rs_pg:  .byte 64, 40, 32
rs_sz:  .byte $40, $28, $20

; ---- SRAM access ------------------------------------------------------------------
; setsa: address A (bits 21:16), X (15:8), Y (7:0)
setsa:  STY SRA0
        STX SRA1
        STA SRA2
        RTS
srw:    BIT SRS                 ; write A, keeps A, X, Y
        BMI srw
        STA SRD
        RTS

srr:    BIT SRS                 ; read the next byte into A, keeps X, Y
        BMI srr
        STA SRR
@w:     BIT SRS
        BMI @w
        LDA SRD
        RTS

; ============================================================================
; Variables of the parts below (SD card, FAT32, directory, screen, input, menu)
; ============================================================================
lshown  = $02           ; drawlist: ftop of the list on the screen, $FF = no list there
lcur    = $03           ; drawlist: row of the cursor on the screen
FATBUF  = $2000         ; 512 bytes: cached FAT sector, also the check buffer after writing
LNB     = $5F40         ; 32 bytes: VFAT long name being collected
sclkm   = $A1           ; SPIC bit 1: 0 slow, 2 fast
carg    = $A2           ; 4 bytes command argument, high byte first
ccrc    = $A6           ; last byte of the command (CRC7, stop bit)
r1last  = $A7           ; R1 of the last command
istep   = $A8           ; result of cardinit: 0 or $80 + step reached
r1cmd8  = $A9           ; R1 of the last CMD8 of cardinit
tries   = $AA           ; tries within cardinit
initn   = $AB           ; initialisations left (initsd)
readn   = $AC           ; attempts left (rdsec)
tmof    = $AD           ; timeout: last value of FRAME
tmoc    = $AE           ; timeout: frames left
bytad   = $AF           ; 1: the card takes byte addresses
adrfix  = $B0           ; 2 bytes, per card: 0 = as CMD58 says, 1 = blocks, 2 = bytes (found out by mount)
probe   = $B2           ; rdsec: an address error is an expected result (mount tries both kinds of address)
aderr   = $B3           ; rdsec: the card refused the address
pend    = $B4           ; rdsec: BUF still has to go to the SRAM, done while the new sector comes in
sbs     = $B5           ; sector within the cluster (stream)
bpos    = $B6           ; 2 bytes position in BUF (stream)
left    = $B8           ; 3 bytes of the file not yet taken (stream)
bar     = $BB           ; progress bar: next column
barn    = $BC           ; progress bar: sectors to the next block
vlba    = $BD           ; 4 bytes boot sector of the volume
fatlba  = $C1           ; 4 bytes first sector of the FAT in use
fatsz   = $C5           ; 4 bytes sectors per FAT
datlba  = $C9           ; 4 bytes first sector of cluster 2
maxcl   = $CD           ; 4 bytes first cluster number that does not exist
volend  = $D1           ; 4 bytes first sector behind the volume
flba    = $D5           ; 4 bytes sector in FATBUF
fvalid  = $D9           ; FATBUF holds sector flba
nfat    = $DA           ; number of FATs
spc     = $DB           ; sectors per cluster
spcsh   = $DC           ; the same as a power of 2
onefat  = $DD           ; not 0: the FATs are not mirrored (never written then)
wa      = $DE           ; 4 bytes work
fentp   = $E2           ; 2 bytes pointer to a FAT entry in FATBUF
dp      = $E4           ; 2 bytes pointer to a directory entry in BUF
dsn     = $E6           ; sector within the cluster (directory)
dcnt    = $E7           ; 2 bytes sectors read (endless chain)
fkind   = $E9           ; findin: 1 directory, 3 file
lseq    = $EA           ; long name: sequence number of the last part
lsum    = $EB           ; long name: checksum of the 8.3 name
cnt     = $EC           ; small loop counter
hx      = $ED           ; hexbyte, LFN: saved byte
sx      = $EE           ; saved X
rept    = $EF           ; getinp: frames to the next repeat, 0 = no repeat
mtop    = $F0           ; menu: first visible line (index into mlines)
mrow    = $F1           ; menu, list: row being drawn
prp     = $F2           ; 2 bytes prints: list pointer
cpp     = $F4           ; 2 bytes SETUP.CFG: read position
vp      = $F6           ; 2 bytes writing: data that must be on the card
kfat    = $F8           ; number of a FAT
slotk   = $F9           ; first byte of the directory slot (0 or $E5)
slotp   = $FA           ; 2 bytes pointer to the slot in BUF
mntn    = $FC           ; mount: attempts left
badb    = $FD           ; mount: a FAT32 volume with a wrong BPB was seen
prow    = $FE           ; prints: next column
adold   = $FF           ; mount: adrfix before the other kind of address was tried
slotl   = $0A8C         ; 4 bytes sector of the directory slot
fsec    = $0A90         ; 4 bytes sector of the entry of the new cluster in the first FAT
fsinfo  = $0A94         ; 2 bytes FSINFO sector (relative)
resv    = $0A96         ; 2 bytes reserved sectors
media   = $0A98         ; mount: media byte of the boot sector
pno     = $0A99         ; mount: partition being tried
ptab    = $0AAC         ; 16 bytes start sectors of the 4 partitions (0 = none)

; 32-bit numbers in the zero page, addressed by X and Y; X and Y are kept
mov4:   LDA $0000,Y             ; (X) = (Y)
        STA $00,X
        LDA $0001,Y
        STA $01,X
        LDA $0002,Y
        STA $02,X
        LDA $0003,Y
        STA $03,X
        RTS
add4:   CLC                     ; (X) += (Y), C = overflow
        LDA $00,X
        ADC $0000,Y
        STA $00,X
        LDA $01,X
        ADC $0001,Y
        STA $01,X
        LDA $02,X
        ADC $0002,Y
        STA $02,X
        LDA $03,X
        ADC $0003,Y
        STA $03,X
        RTS
sub4:   SEC                     ; (X) -= (Y), C = 0 below zero
        LDA $00,X
        SBC $0000,Y
        STA $00,X
        LDA $01,X
        SBC $0001,Y
        STA $01,X
        LDA $02,X
        SBC $0002,Y
        STA $02,X
        LDA $03,X
        SBC $0003,Y
        STA $03,X
        RTS
cmp4:   LDA $00,X               ; C = 1 if (X) >= (Y)
        CMP $0000,Y
        LDA $01,X
        SBC $0001,Y
        LDA $02,X
        SBC $0002,Y
        LDA $03,X
        SBC $0003,Y
        RTS
inc4:   INC $00,X               ; (X) += 1
        BNE @x
        INC $01,X
        BNE @x
        INC $02,X
        BNE @x
        INC $03,X
@x:     RTS
zero4:  LDA #0                  ; (X) = 0
        STA $00,X
        STA $01,X
        STA $02,X
        STA $03,X
        RTS

; ============================================================================
; SIO disk emulation (sio_handler)
; ============================================================================
sio_flush:
@l:     LDA SIORS
        BEQ @d
        LDA SIORX
        JMP @l
@d:     LDA #0
        STA scnt
        STA slast
        RTS

sio_poll:
        LDA SIORS               ; entries waiting?
        BNE @get
        RTS
@get:   LDA SIORX
        STA sbyte
        LDA SIOHI
        AND #$7F                ; command count (0 = not part of a command frame)
        BEQ @x0
        CMP slast
        BEQ @end                ; same count again = command line went high
        STA slast
        CMP #6
        BCS @x
        TAX
        LDA sbyte
        STA scmd-1,X
        STX scnt
        RTS
@end:   LDA #0
        STA slast
        LDA scnt
        CMP #5
        BNE @x
        LDA #0
        STA scnt
        JMP sio_cmd
@x0:    LDA #0
        STA slast
@x:     LDA #0
        STA scnt
        RTS

; checksum of A bytes at (ptr) -> A
ck_add: CLC
        ADC ssum
        ADC #0
        STA ssum
        RTS

sio_cmd:
        LDA #0
        STA ssum
        LDX #0
@ck:    LDA scmd,X
        JSR ck_add
        INX
        CPX #4
        BNE @ck
        LDA ssum
        CMP scmd+4
        BEQ @ok
        RTS
@ok:    LDA scmd                ; device $31-$34
        SEC
        SBC #$31
        CMP #4
        BCC @dv
        RTS
@dv:    STA sdrv
        ASL A
        ASL A
        ASL A
        ASL A
        STA sdp
        LDA #>DRV
        STA sdp+1
        LDY #0
        LDA (sdp),Y
        AND #$01
        BNE @ld
        RTS                     ; no image: stay silent (timeout on the Atari)
@ld:    JSR siospd
        LDA scmd+2
        STA ssec
        LDA scmd+3
        STA ssec+1
        LDA scmd+1
        AND #$7F                ; bit 7 = high speed variant (the speed is measured, see siospd)
        CMP #$52
        JEQ c_read
        CMP #$53
        JEQ c_stat
        CMP #$57
        JEQ c_write
        CMP #$50
        JEQ c_write
        CMP #$21
        JEQ c_format
        CMP #$22
        JEQ c_format
        CMP #$4E
        JEQ c_percom
        CMP #$3F
        JEQ c_speed
        LDA #'N'
        JMP sio_tx

; siospd: answer at the speed of the command. With DISK SPEED 1X always 19200 baud, else the
; measured bit time decides: 2 * (divisor + 7) - 1 = 93 / 45 / 29
siospd: LDX #93
        LDA dspd
        BEQ @s
        LDA SIODIV
        CMP #69
        BCS @s
        LDX #45
        CMP #37
        BCS @s
        LDX #29
@s:     CPX sdiv
        BEQ @x
        STX sdiv
        STX SIODIV              ; taken over after an idle bit time (up to 52 us): only then the
        LDX #1                  ; first byte of the answer already has the new speed
        JMP dly
@x:     RTS

; ---- ?: high speed divisor (US Doubler); a drive at 1X does not know the command ----------
c_speed:LDA dspd
        BNE @ok
        LDA #'N'
        JMP sio_tx
@ok:    JSR ack
        JSR cmpl
        LDA #0
        STA ssum
        LDX dspd
        LDA dsdiv,X
        JSR txck
        LDA ssum
        JMP sio_tx

; sio_tx: send A (waits while the FIFO is full)
sio_tx: PHA
@w:     LDA SIOTS
        LDA SIOHI
        AND #$02
        BNE @w
        PLA
        STA SIOTX
        RTS

; sio_drain: wait until the FIFO is empty, then X * 100 us. The last byte is still being
; shifted out then (one byte at 19200 baud = 520 us).
; Gaps like a real drive: the original Atari OS (XL/XE rev. 2/3) only arms the receiver for
; 'C' after it has handled the ACK, and for the data frame after 'C'. A byte that comes
; too early is lost (timeout, retries: the load stalls), above all when DLIs/VBI slow
; the Atari down. AltirraOS does not need the gaps.
sio_drain:
@w:     LDA SIOTS
        LDA SIOHI
        AND #$01
        BEQ @w
; dly: X * ~100 us (7.09 MHz: 141 * 5 cycles + 5)
dly:    LDY #141
@l:     DEY
        BNE @l
        DEX
        BNE dly
        RTS

; ack: 'A', end of the byte + ~1 ms (SIO t5 >= 250 us) before 'C'
ack:    LDA #'A'
        JSR sio_tx
        LDX #16
        JMP sio_drain

; cmpl: 'C' before a data frame, end of the byte + ~0.5 ms
cmpl:   LDA #'C'
        JSR sio_tx
        LDX #10
        JMP sio_drain

; secaddr: sector ssec of drive sdrv -> SRAM address (setsa), slen
; C=1 sector out of range
secaddr:LDA ssec
        ORA ssec+1
        BEQ @bad
        LDY #3                  ; ssec <= sectors?
        LDA (sdp),Y
        CMP ssec+1
        BCC @bad
        BNE @in
        DEY
        LDA (sdp),Y
        CMP ssec
        BCC @bad
@in:    LDY #1
        LDA (sdp),Y
        BEQ @s128
        LDA ssec+1              ; 256 byte sectors: sectors 1-3 have 128 bytes
        BNE @s256
        LDA ssec
        CMP #4
        BCS @s256
@s128:  LDA #$80
        STA slen
        SEC                     ; t = n - 1
        LDA ssec
        SBC #1
        STA tmp
        LDA ssec+1
        SBC #0
        STA tmp2
        LDA tmp                 ; off = t << 7 + 16
        LSR tmp2
        ROR A
        STA sa0+1
        LDA #0
        ROR A
        ORA #$10
        STA sa0
        LDA tmp2
        STA sa0+2
        JMP @base
@s256:  LDA #0
        STA slen
        SEC                     ; off = (n - 4) << 8 + $190
        LDA ssec
        SBC #4
        STA sa0+1
        LDA ssec+1
        SBC #0
        STA sa0+2
        LDA #$90
        STA sa0
        INC sa0+1
        BNE @base
        INC sa0+2
@base:  LDY #13                 ; + start of the image: $30 + 3 * drive (bits 21:16)
        LDA (sdp),Y
        BNE @big
        LDA sdrv
        ASL A
        ADC sdrv
        ADC #$30
@big:   CLC
        ADC sa0+2
        STA sa0+2
        LDY sa0
        LDX sa0+1
        JSR setsa
        CLC
        RTS
@bad:   SEC
        RTS

; drvsnd: drive sound for sector ssec of drive sdrv: head steps from the last track.
; Track = (ssec - 1) / 18, 26 sectors per track with 1040 sectors; other images from 1024
; sectors on are scaled down (0..56). About 0.1 ms; the SRAM address set by secaddr stays valid
drvsnd: SEC
        LDA ssec
        SBC #1
        STA tmp
        LDA ssec+1
        SBC #0
        STA tmp2
        LDY #3
        LDA (sdp),Y
        STA sptrk
        CMP #>1040
        BNE @sc
        LDX #26
        DEY
        LDA (sdp),Y
        CMP #<1040
        BEQ @18
        LDA sptrk
@sc:    LDX #18
@hv:    CMP #4
        BCC @18
        LSR tmp2
        ROR tmp
        LSR A
        BPL @hv
@18:    STX sptrk
        LDA #0                  ; remainder
        LDX #16
@d:     ASL tmp
        ROL tmp2
        ROL A
        CMP sptrk
        BCC @n
        SBC sptrk
        INC tmp
@n:     DEX
        BNE @d
        LDX sdrv
        LDA tmp
        SEC
        SBC TRK,X
        BCS @p
        EOR #$FF
        ADC #1
@p:     CMP #41
        BCC @s
        LDA #40
@s:     LDY tmp                 ; back to track 0 (from another one): bit 7
        BNE @t
        CMP #0
        BEQ @t
        ORA #$80
@t:     STA DRVSND
        LDA tmp
        STA TRK,X
        RTS

; ---- R: read sector ---------------------------------------------------------------
c_read: JSR ack
        JSR secaddr
        BCC @ok
        LDA #'E'
        JMP sio_tx
@ok:    JSR drvsnd
        JSR cmpl
        LDA #0
        STA ssum
        LDX slen                ; $80 -> 128 bytes, $00 -> 256 bytes
@l:     JSR srr
        JSR txck
        INX
        BNE @l
        LDA ssum
        JMP sio_tx

; ---- S: status --------------------------------------------------------------------
c_stat: JSR ack
        JSR cmpl
        LDA #0
        STA ssum
        STA tmp
        LDY #1
        LDA (sdp),Y
        BEQ @sd
        LDA #$20                ; double density
        STA tmp
        BNE @st
@sd:    LDY #3                  ; 1040 sectors of 128 bytes: enhanced density
        LDA (sdp),Y
        CMP #>1040
        BNE @st
        DEY
        LDA (sdp),Y
        CMP #<1040
        BNE @st
        LDA #$80
        STA tmp
@st:    LDA tmp
        JSR txck
        LDA #$FF
        JSR txck
        LDA #$E0
        JSR txck
        LDA #$00
        JSR txck
        LDA ssum
        JMP sio_tx

; txck: send A, add it to the checksum
txck:   PHA
        JSR ck_add
        PLA
        JMP sio_tx

; ---- N: read PERCOM block -----------------------------------------------------------
c_percom:
        JSR ack
        LDY #3                  ; sectors per track = sectors / 40 (approx.: 18, 26, ...), 16 bits
        LDA (sdp),Y
        STA tmp2
        DEY
        LDA (sdp),Y
        STA tmp
        LDX #0
        LDY #0
@dv:    LDA tmp
        SEC
        SBC #40
        STA tmp
        LDA tmp2
        SBC #0
        STA tmp2
        BCC @dd
        INX
        BNE @dv
        INY
        BNE @dv
@dd:    STX tmp
        STY tmp2
        JSR cmpl
        LDA #0
        STA ssum
        LDA #40                 ; tracks
        JSR txck
        LDA #0                  ; step rate
        JSR txck
        LDA tmp2
        JSR txck
        LDA tmp
        JSR txck
        LDA #0                  ; sides - 1
        JSR txck
        LDY #1
        LDA (sdp),Y
        BEQ @fm
        LDA #4                  ; MFM
        JSR txck
        LDA #1                  ; 256 bytes
        JSR txck
        LDA #0
        JMP @r
@fm:    LDY #3
        LDA (sdp),Y
        CMP #>1040
        BNE @fm0
        LDA #4                  ; enhanced: MFM, 128 bytes
        BNE @fm1
@fm0:   LDA #0
@fm1:   JSR txck
        LDA #0
        JSR txck
        LDA #$80
@r:     JSR txck
        LDA #$FF                ; drive online
        JSR txck
        LDA #0
        JSR txck
        LDA #0
        JSR txck
        LDA #0
        JSR txck
        LDA ssum
        JMP sio_tx

; ---- W/P: write sector --------------------------------------------------------------
c_write:JSR secaddr
        BCC @ok
        LDA #'N'
        JMP sio_tx
@ok:    JSR drvsnd
        JSR ack
        ; receive the data frame: slen bytes + checksum
        LDA FRAME
        CLC
        ADC #25
        STA stmo
        LDX slen
        LDY #0
@rx:    LDA FRAME
        CMP stmo
        BEQ @tmo
        LDA SIORS
        BEQ @rx
        LDA SIORX
        STA SBUF,Y
        INY
        INX
        BNE @rx
@rc:    LDA FRAME
        CMP stmo
        BEQ @tmo
        LDA SIORS
        BEQ @rc
        LDA SIORX
        STA sbyte
        LDA #0
        STA ssum
        LDX slen
        LDY #0
@cs:    LDA SBUF,Y
        JSR ck_add
        INY
        INX
        BNE @cs
        LDA ssum
        CMP sbyte
        BEQ @wok
        LDA #'N'
        JMP sio_tx
@tmo:   JMP sio_flush
@wok:   LDX #9                  ; data frame -> ACK: SIO t4 >= 850 us
        JSR dly
        JSR ack
        LDX slen
        LDY #0
@wr:    LDA SBUF,Y
        JSR srw
        INY
        INX
        BNE @wr
        JSR sio_flush
        LDA #'C'
        JMP sio_tx

; ---- !: format (clear the image) -----------------------------------------------------
c_format:
        JSR ack
        LDA #1                  ; sector 1 -> start of the data
        STA ssec
        LDA #0
        STA ssec+1
        JSR secaddr
        JSR drvsnd              ; to track 0, then over the whole disk
        LDA #39
        STA DRVSND
        LDX sdrv
        STA TRK,X
        LDA #$02                ; clear up to 192K - 16
        STA tmp
        LDY #0
        LDX #0
@cl:    LDA #0
        JSR srw
        INY
        BNE @cl
        INX
        BNE @cl
        DEC tmp
        BNE @cl
        JSR cmpl
        LDA #0
        STA ssum
        LDY #1
        LDA (sdp),Y
        BEQ @f128
        LDX #0
        BEQ @ff
@f128:  LDX #$80
@ff:    LDA #$FF
        JSR txck
        INX
        BNE @ff
        LDA ssum
        JMP sio_tx

; ============================================================================
; Menu
; ============================================================================
menu:   LDA ctrl_sh             ; OSD on, Atari paused
        ORA #$21
        STA ctrl_sh
        STA CTRL
        LDA #0
        STA dirty
        STA confirm
        STA rept
        JSR rawinp              ; what is held now does not count
        STA inp_prev
@draw:  JSR drawmenu
@loop:  JSR waitfr
        LDA BTN                 ; DRIVE or pad START released: close
        TAX
        EOR #$FF
        AND btn_prev
        STX btn_prev
        AND #$09
        BNE @close
        LDX PS2A                ; F12 newly pressed: close
        LDA ps2_prev
        STX ps2_prev
        EOR #$FF
        AND ps2_prev
        BMI @close
        JSR getinp
        BEQ @loop
        CMP #3
        BEQ @do3
        LDX #0
        STX confirm
        CMP #7
        BEQ @do3
        CMP #4
        BEQ @close
        CMP #1
        BEQ @up
        CMP #2
        BEQ @down
        STA tmp                 ; 5 left, 6 right
        JSR menu_do
        JMP @draw
@do3:   LDA #3
        STA tmp
        JSR menu_do
        BCC @draw
        BCS @close
@up:    DEC sel
        BPL @draw
        LDA #NITEMS-1
        STA sel
        BNE @draw
@down:  INC sel
        LDA sel
        CMP #NITEMS
        BCC @draw
        LDA #0
        STA sel
        BEQ @draw

@close: LDA cfgchg
        BEQ @nc
        JSR cfgsave
@nc:    LDA dirty
        BEQ @nd
        JSR wrcfg
        JSR coldrst
@nd:    LDA ctrl_sh
        AND #$DE
        STA ctrl_sh
        STA CTRL
        JMP sio_flush

; menu_do: item sel, tmp = 3 (ENTER / SPACE), 5 (left), 6 (right). C=1 -> close the menu
menu_do:LDA sel
        ASL A
        TAX
        LDA mdo,X
        STA jvec
        LDA mdo+1,X
        STA jvec+1
        JMP (jvec)
mdo:    .word md_cold, md_file, md_file, md_file, md_file, md_file, md_cas
        .word md_sd, md_dspd, md_dsnd, md_pad, md_noup, md_joy, md_mach, md_os
        .word md_bas, md_ram, md_spd, md_vbxe, md_ster, md_scan, md_vout, md_next

; D1-D4, cartridge: ENTER -> file list (C=1 from browse: XEX / cartridge started, close)
md_file:LDX tmp
        CPX #3
        BNE md_nc
        LDX sel                 ; items 1..5 -> D1..D4, cartridge
        DEX
        STX ftype
        JMP browse
md_nc:  CLC
        RTS

; cassette: ENTER file, LEFT/RIGHT tape speed
md_cas: LDA tmp
        CMP #3
        BEQ @cf
        LDA tspd
        LDX #3
        JSR stepv
        STA tspd
        JMP md_sv
@cf:    LDA #5
        STA ftype
        JMP browse

; machine XL/XE <-> 400/800; the memory size goes back to the default of the machine
md_mach:LDA cfg0_sh
        EOR #$08
        AND #$F8
        TAX
        AND #$08
        BEQ @xl
        TXA
        ORA #$03                ; 400/800: 48K
        BNE @s
@xl:    TXA
        ORA #$01                ; XL/XE: 128K
@s:     STA cfg0_sh
        JMP md_chg

; OS: ENTER -> ROM file (slot of the machine)
md_os:  LDX tmp
        CPX #3
        BNE md_nc
        JSR osslot
        STA rslot
md_rom: LDA #6
        STA ftype
        JMP browse

; BASIC: ENTER -> ROM file, LEFT/RIGHT on/off (OPTION held at the cold start); XL/XE only
md_bas: LDA cfg0_sh
        AND #$08
        BNE md_nc
        LDA tmp
        CMP #3
        BNE @t
        LDA #2
        STA rslot
        BNE md_rom
@t:     LDA cfg1_sh
        EOR #$20
        STA cfg1_sh
        JMP md_chg

; memory: XL/XE 64K..1088K (0..6), 400/800 8K..52K (0..4)
md_ram: LDX #7
        LDA cfg0_sh
        AND #$08
        BEQ @x
        LDX #5
@x:     LDA cfg0_sh
        AND #$07
        JSR stepv
        STA tmp2
        LDA cfg0_sh
        AND #$F8
        ORA tmp2
        STA cfg0_sh
        JMP md_chg

; VBXE off / $D640 / $D740
md_vbxe:LDA cfg1_sh
        AND #$03
        LDX #3
        JSR stepv
        STA tmp2
        LDA cfg1_sh
        AND #$FC
        ORA tmp2
        STA cfg1_sh
        JMP md_chg

; POKEY stereo / mono
md_ster:LDA cfg1_sh
        EOR #$10
        STA cfg1_sh
        JMP md_chg

; CPU speed 1, 2, 4, 8, 16 (one-hot), no restart
md_spd: LDA spd_sh
        LDX tmp
        CPX #5
        BEQ @sl
        ASL A                   ; faster
        CMP #32
        BCC @ss
        LDA #1
        BNE @ss
@sl:    LSR A                   ; slower
        BNE @ss
        LDA #16
@ss:    STA spd_sh
        STA SPEED
        JMP md_sv

md_scan:LDA ctrl_sh
        EOR #$10
        JMP md_ctl
md_joy: LDA ctrl_sh
        EOR #$04
        JMP md_ctl
; VIDEO OUT: VGA connector 31 kHz (VGA) or 15 kHz RGB with composite sync (CFG2 bit 4)
md_vout:LDA #$10
        BNE md_c2
; DISABLE UP: with A or C as up the direction pad gives no up (CFG2 bit 5)
md_noup:LDA #$20
md_c2:  EOR cfg2_sh
        STA cfg2_sh
        STA CFG2
        JMP md_sv
md_ctl: STA ctrl_sh
        STA CTRL
        JMP md_sv

; Mega Drive pad buttons: 0 standard, 1 A = up / C = fire 2, 2 A = fire 3 / C = fire 2 (CFG2 3:2)
md_pad: LDA cfg2_sh
        LSR A
        LSR A
        AND #$03
        LDX #4
        JSR stepv
        ASL A
        ASL A
        STA tmp2
        LDA cfg2_sh
        AND #$F3
md_c2s: ORA tmp2
        STA cfg2_sh
        STA CFG2
        JMP md_sv

; DISK SOUND: 0 off, 1 low, 2 high (CFG2 bits 7:6)
md_dsnd:JSR dsnd
        LDX #3
        JSR stepv
        LSR A
        ROR A
        ROR A
        STA tmp2
        LDA cfg2_sh
        AND #$3F
        JMP md_c2s
; DISK SPEED: 0 1X, 1 2X, 2 3X; works at once
md_dspd:LDA dspd
        LDX #3
        JSR stepv
        STA dspd
        JSR dspwr
        JMP md_sv
; dsnd: drive sound setting -> A
dsnd:   LDA cfg2_sh
        ASL A
        ROL A
        ROL A
        AND #$03
        RTS

; SD CARD: card for the disk, cartridge and tape lists (SETUP.CFG and ROM files stay on
; the card found at power-up); each card keeps its own remembered directories
md_sd:  LDA sdcard
        LDX #2
        JSR stepv
        STA sdcard
        JMP md_sv

md_cold:LDA tmp
        CMP #3
        JNE md_nc
        LDA #1
        STA dirty
        SEC
        RTS

; back to the Next (ENTER twice)
md_next:LDA tmp
        CMP #3
        JNE md_nc
        LDA confirm
        BNE @next
        LDA #1
        STA confirm
        CLC
        RTS
@next:  LDA ctrl_sh
        ORA #$08
        STA CTRL
@hang:  JMP @hang

; md_chg: setting changed, cold start when the menu closes; md_sv: setting to be saved
md_chg: LDA #1
        STA dirty
md_sv:  LDA #1
        STA cfgchg
        CLC
        RTS

; stepv: value A in 0..X-1 one step left (tmp = 5) or right, wrapping
stepv:  STX tmp2
        LDX tmp
        CPX #5
        BEQ @l
        CLC
        ADC #1
        CMP tmp2
        BCC @r
        LDA #0
@r:     RTS
@l:     SEC
        SBC #1
        BCS @r
        LDX tmp2
        DEX
        TXA
        RTS

; osslot: ROM slot of the OS for the selected machine (0 XL/XE, 1 400/800)
osslot: LDA cfg0_sh
        AND #$08
        LSR A
        LSR A
        LSR A
        RTS

; drawmenu: title and 15 lines of mlines (items and section headings), scrolled so that sel is
; visible, with its heading if it is the first item of a section. Every line is built at its
; place, the screen is not cleared as a whole (no flicker).
drawmenu:
        LDX #0                  ; X = line of sel
@f:     INX
        LDA mlines,X
        CMP sel
        BNE @f
        LDA mlines-1,X          ; mtop <= line of sel, or of the heading above it
        BMI @h
        STX tmp
        BPL @c
@h:     DEX
        STX tmp
        INX
@c:     LDA tmp
        CMP mtop
        BCS @t1
        STA mtop
@t1:    TXA                     ; line of sel <= mtop + 14
        SEC
        SBC #14
        BCC @t2
        CMP mtop
        BCC @t2
        STA mtop
@t2:    LDA #0
        STA mrow
        JSR clrline
        LDX #<m_title
        LDY #>m_title
        JSR prints
        LDA #1
        STA mrow
@row:   JSR clrline
        JSR @item
        BPL @it
        JSR heading
        JMP @nx
@it:    ASL A
        TAX
        LDA labels,X
        STA ptr
        LDA labels+1,X
        STA ptr+1
        LDY #0
@lb:    LDA (ptr),Y             ; label from column 1
        CMP #$FF
        BEQ @le
        INY
        STA (ptr2),Y
        BNE @lb
@le:    JSR @item
        STA tmp2
        JSR value
        JSR @item
        CMP sel
        BNE @nx
        JSR invline
@nx:    INC mrow
        LDA mrow
        CMP #16
        BNE @row
        RTS
@item:  LDA mrow                ; entry of mlines shown in row mrow
        CLC
        ADC mtop
        TAX
        LDA mlines-1,X
        RTS

; heading: section name of entry A ($80 + n) in the middle of a dashed line in the row (ptr2)
heading:AND #$7F
        ASL A
        TAX
        LDA heads,X
        STA ptr
        LDA heads+1,X
        STA ptr+1
        LDY #30
        LDA #'-'
@d:     STA (ptr2),Y
        DEY
        BNE @d
        LDA (ptr),Y             ; first byte: column
        CLC
        ADC ptr2
        STA ptr2
        BCC @n
        INC ptr2+1
@n:     INY
        LDA (ptr),Y
        CMP #$FF
        BEQ @x
        STA (ptr2),Y
        BNE @n
@x:     RTS

; clrline: spaces into row mrow, ptr2 = the row
clrline:LDA mrow
        JSR rowadr
        LDY #31
        LDA #$20
@c:     STA (ptr2),Y
        DEY
        BPL @c
        RTS

; invline: columns 1-30 of the row (ptr2) inverse, or normal again
invline:LDY #30
@i:     LDA (ptr2),Y
        EOR #$80
        STA (ptr2),Y
        DEY
        BNE @i
        RTS

; value of item tmp2 into the row (ptr2), from column 12
value:  LDA #12
        STA col
        LDA tmp2
        ASL A
        TAX
        LDA vtab,X
        STA jvec
        LDA vtab+1,X
        STA jvec+1
        JMP (jvec)
vtab:   .word vl_cold, vl_drv, vl_drv, vl_drv, vl_drv, vl_cart, vl_cas
        .word vl_sd, vl_dspd, vl_dsnd, vl_pad, vl_noup, vl_joy, vl_mach, vl_os
        .word vl_bas, vl_ram, vl_spd, vl_vbxe, vl_ster, vl_scan, vl_vout, vl_next

vl_cold:LDA #<s_fdd             ; hint: a new floppy boots after the cold start
        LDX #>s_fdd
        JMP vstr

vl_drv: LDX tmp2                ; drive: name or "-" (items 1..4)
        DEX
        TXA
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA DRV,X
        AND #$01
        BEQ vl_empty
        LDY #12
@dn:    LDA DRV+4,X
        STA (ptr2),Y
        INX
        INY
        CPY #20
        BNE @dn
vl_rts: RTS
vl_empty:
        LDA #<s_empty
        LDX #>s_empty
        JMP vstr

vl_cart:LDA cart_sh
        BEQ vl_empty
        LDY #12
        LDX #0
@cn:    LDA CNAME,X
        STA (ptr2),Y
        INX
        INY
        CPY #20
        BNE @cn
        RTS

vl_cas: LDY #22                 ; cassette: speed at column 22, name at 12
        LDX tspd
        LDA spdch,X
        STA (ptr2),Y
        INY
        LDA #'X'-64
        STA (ptr2),Y
        LDA tins
        BEQ vl_empty
        LDY #12
        LDX #0
@vcn:   LDA TNAME,X
        STA (ptr2),Y
        INX
        INY
        CPY #20
        BNE @vcn
        RTS

vl_mach:LDA cfg0_sh
        AND #$08
        BNE @8
        LDA #<s_xl
        LDX #>s_xl
        JMP vstr
@8:     LDA #<s_800
        LDX #>s_800
        JMP vstr

vl_os:  JSR osslot
        JMP vrom

vl_bas: LDA cfg0_sh
        AND #$08
        BEQ @xl
        LDA #<s_xlonly
        LDX #>s_xlonly
        JMP vstr
@xl:    LDA cfg1_sh
        AND #$20
        BNE @off
        LDA #<s_on
        LDX #>s_on
        BNE @s
@off:   LDA #<s_off
        LDX #>s_off
@s:     JSR vstr
        LDA #16
        STA col
        LDA #2
        JMP vrom

vl_ram: LDA cfg0_sh
        AND #$08
        BNE @8
        LDA cfg0_sh
        AND #$07
        LDX #<s_ram
        LDY #>s_ram
        JMP vtabl
@8:     LDA cfg0_sh
        AND #$07
        LDX #<s_ram8
        LDY #>s_ram8
        JMP vtabl

vl_vbxe:LDA cfg1_sh
        AND #$03
        LDX #<s_vbxe
        LDY #>s_vbxe
        JMP vtabl

vl_ster:LDA cfg1_sh
        AND #$10
        BEQ @mono
        LDA #<s_stereo
        LDX #>s_stereo
        JMP vstr
@mono:  LDA #<s_mono
        LDX #>s_mono
        JMP vstr

vl_spd: LDX #0                  ; 1 -> 0, 2 -> 1, 4 -> 2, 8 -> 3, 16 -> 4
        LDA spd_sh
@sp:    LSR A
        BEQ @spd
        INX
        BNE @sp
@spd:   TXA
        LDX #<s_speed
        LDY #>s_speed
        JMP vtabl

vl_scan:LDA ctrl_sh
        AND #$10
        JMP vonoff
vl_joy: LDA ctrl_sh
        AND #$04
vonoff: BEQ @off
        LDA #<s_on
        LDX #>s_on
        JMP vstr
@off:   LDA #<s_off
        LDX #>s_off
        JMP vstr

vl_pad: LDA cfg2_sh
        LSR A
        LSR A
        AND #$03
        LDX #<s_pad
        LDY #>s_pad
        JMP vtabl

vl_noup:LDA cfg2_sh
        AND #$20
        JMP vonoff

vl_dsnd:JSR dsnd
        LDX #<s_dsnd
        LDY #>s_dsnd
        JMP vtabl

vl_dspd:LDA dspd
        LDX #<s_dspd
        LDY #>s_dspd
        JMP vtabl

vl_vout:LDA cfg2_sh
        LSR A
        LSR A
        LSR A
        LSR A
        AND #$01
        LDX #<s_vout
        LDY #>s_vout
        JMP vtabl

vl_sd:  LDA sdcard
        LDX #<s_sdc
        LDY #>s_sdc
        JMP vtabl

vl_next:LDA confirm
        JEQ vl_rts
        LDA #<s_sure
        LDX #>s_sure
; vstr: text (A/X) terminated by $FF at column col
vstr:   STA ptr
        STX ptr+1
        LDY #0
@sc:    LDA (ptr),Y
        CMP #$FF
        BEQ @se
        STY tmp
        PHA
        TYA
        CLC
        ADC col
        TAY
        PLA
        STA (ptr2),Y
        LDY tmp
        INY
        BNE @sc
@se:    RTS

; vtabl: entry A of a table of 12-character texts (X/Y) at column 12
vtabl:  STX ptr
        STY ptr+1
        TAX
@tl:    DEX
        BMI @tf
        CLC
        LDA ptr
        ADC #12
        STA ptr
        BCC @tl
        INC ptr+1
        BNE @tl
@tf:    LDY #0
@tc:    LDA (ptr),Y
        STY tmp
        PHA
        TYA
        CLC
        ADC #12
        TAY
        PLA
        STA (ptr2),Y
        LDY tmp
        INY
        CPY #12
        BNE @tc
        RTS

; vrom: name of the ROM file of slot A (up to 8 characters) or "ALTIRRA" at column col
vrom:   STA tmp
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA ROMN,X
        BNE @f
        LDA #<s_alt
        LDX #>s_alt
        JMP vstr
@f:     LDA tmp                 ; long name
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA ROML,X
        BEQ @s
        LDY col
@l:     LDA ROML,X
        BEQ @e
        JSR asc2scr
        STA (ptr2),Y
        INX
        INY
        CPY #32
        BNE @l
        RTS
@s:     LDA tmp                 ; no long name: NAME.EXT
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA #8
        STA tmp
        LDY col
@c:     LDA ROMN,X
        CMP #' '
        BEQ @d
        JSR asc2scr
        STA (ptr2),Y
        INX
        INY
        DEC tmp
        BNE @c
@d:     TXA                     ; extension
        AND #$F0
        TAX
        LDA ROMN+8,X
        CMP #' '
        BEQ @e
        LDA #'.'
        JSR asc2scr
        STA (ptr2),Y
        INY
        LDA #3
        STA tmp
@x:     LDA ROMN+8,X
        CMP #' '
        BEQ @e
        JSR asc2scr
        STA (ptr2),Y
        INX
        INY
        DEC tmp
        BNE @x
@e:     RTS

; ============================================================================
; Input: PS/2 keys, membrane keyboard, joysticks
; ============================================================================
; rawinp: A = 0 none, 1 up, 2 down, 3 select, 4 back, 5 left, 6 right, 7 space
rawinp: LDA PS2A
        AND #$7F
        BEQ @kb
        LDX #$FF
@p:     INX
        LSR A
        BCC @p
        LDA ps2code,X
        RTS
@kb:    LDA KEYS+7              ; CAPS + SPACE = BREAK
        LSR A
        BCC @nb
        LDA KEYS
        LSR A
        BCC @nb
        LDA #4
        RTS
@nb:    LDX #0
@m:     LDY keylist,X           ; membrane: row, columns, code
        BMI @joy
        LDA KEYS,Y
        AND keylist+1,X
        BNE @hit
        INX
        INX
        INX
        BNE @m
@hit:   LDA keylist+2,X
        RTS
@joy:   LDA JOYL
        ORA JOYR
        AND #$1F
        BEQ @x
        LDX #$FF
@j:     INX
        LSR A
        BCC @j
        LDA joycode,X
@x:     RTS
keylist:.byte 3,$60,4                   ; BREAK, EDIT
        .byte 0,$40,1, 4,$08,1, 2,$01,1 ; UP, 7, Q
        .byte 7,$40,2, 4,$10,2, 1,$01,2 ; DOWN, 6, A
        .byte 7,$20,5, 3,$10,5          ; LEFT, 5
        .byte 6,$40,6, 4,$04,6          ; RIGHT, 8
        .byte 6,$01,3, 7,$01,7          ; ENTER, SPACE
        .byte $FF
joycode:.byte 1,2,5,6,3

; getinp: new input, or the repetition of a direction that is held; 0 = nothing
getinp: JSR rawinp
        CMP inp_prev
        BEQ @held
        STA inp_prev
        LDX #18
        STX rept
        TAX
        RTS
@held:  CMP #1
        BEQ @dir
        CMP #2
        BEQ @dir
        CMP #5
        BEQ @dir
        CMP #6
        BNE @none
@dir:   LDX rept
        BEQ @none
        DEC rept
        BNE @none
        LDX #4
        STX rept
        TAX
        RTS
@none:  LDA #0
        RTS

; ============================================================================
; Screen: 16 rows of 32 characters
; ============================================================================
cls:    LDX #$FF
        STX lshown
        INX
        LDA #$20
@c:     STA SCR,X
        STA SCR+$100,X
        INX
        BNE @c
        RTS

; rowptr: ptr2 = row "row"; rowadr: row A. X and Y are kept
rowptr: LDA row
rowadr: ASL A                   ; bits 3:0 -> 8:5
        ASL A
        ASL A
        ASL A
        ASL A
        STA ptr2
        LDA #>SCR
        ADC #0
        STA ptr2+1
        RTS

; hexbyte: A as two digits at (ptr2),Y; X is kept
hexbyte:STA hx
        STX sx
        LSR A
        LSR A
        LSR A
        LSR A
        JSR @d
        LDA hx
        AND #$0F
        JSR @d
        LDX sx
        RTS
@d:     TAX
        LDA hexch,X
        STA (ptr2),Y
        INY
        RTS

; prints: list X/Y of records: row, column, characters, $FF; $FF as row ends the list
prints: STX prp
        STY prp+1
@rec:   JSR @get
        CMP #$FF
        BEQ @x
        JSR rowadr
        JSR @get
        STA prow                ; column
@c:     JSR @get
        CMP #$FF
        BEQ @rec
        LDY prow
        STA (ptr2),Y
        INC prow
        BNE @c
@get:   LDY #0
        LDA (prp),Y
        INC prp
        BNE @x
        INC prp+1
@x:     RTS

; msg: list X/Y, then all keys released, then a new input
msg:    JSR prints
@r:     JSR waitfr
        JSR rawinp
        BNE @r
@p:     JSR waitfr
        JSR rawinp
        BEQ @p
        STA inp_prev
        LDA #0
        STA rept
        RTS

; upc: a-z -> A-Z; asc2scr: ASCII -> screen code. X and Y are kept
upc:    CMP #'a'
        BCC @x
        CMP #'z'+1
        BCS @x
        AND #$DF
@x:     RTS
asc2scr:JSR upc
        CMP #'~'
        BNE @n
        LDA #$1E
@n:     AND #$3F
        RTS

; ============================================================================
; SD cards in SPI mode (SD Physical Layer Simplified Specification, chapter 7)
; ============================================================================
; spff: receive a byte; spx: send A, receive a byte. X and Y are kept, flags from A
spff:   LDA #$FF
spx:    STA SPID
@w:     BIT SPIC
        BMI @w
        LDA SPID
        RTS

; clks: X bytes of clocks
clks:   JSR spff
        DEX
        BNE clks
        RTS

csel:   LDA sdsel               ; chip select on
        ORA sclkm
        ORA #$01
        STA SPIC
        RTS
cdes:   LDA sdsel               ; chip select off, one byte so that the card releases MISO
        ORA sclkm
        STA SPIC
        JMP spff

; timeout in frames, independent of the speed of the loop.
; tmoset: A frames; tmochk: Z = 1 time is up. X and Y are kept
tmoset: STA tmoc
        LDA FRAME
        STA tmof
        RTS
tmochk: LDA FRAME
        CMP tmof
        BEQ @s
        STA tmof
        LDA tmoc
        BEQ @s
        DEC tmoc
@s:     LDA tmoc
        RTS

waitn:  JSR waitfr              ; X frames
        DEX
        BNE waitn
        RTS

; cmd0a: command A without argument; cmd: with carg and ccrc.
; Result R1 (first byte with bit 7 clear) or $FF in A and r1last
cmd0a:  LDX #0
        STX carg
        STX carg+1
        STX carg+2
        STX carg+3
        DEX
        STX ccrc
cmd:    PHA
        JSR spff
        PLA
        JSR spx
        LDX #0
@a:     LDA carg,X
        JSR spx
        INX
        CPX #5                  ; carg and ccrc
        BNE @a
        LDX #16
@r:     JSR spff
        BPL @g
        DEX
        BNE @r
        LDA #$FF
@g:     STA r1last
        CMP #0
        RTS

; gocmd0: chip select on, CMD0
gocmd0: JSR csel
        LDX #0
        STX carg
        STX carg+1
        STX carg+2
        STX carg+3
        LDA #$95
        STA ccrc
        LDA #$40
        JMP cmd

; flush: with chip select, clock out what the card still wants to send (up to 2048 bytes)
flush:  JSR csel
        LDY #8
        LDX #0
@f:     JSR spff
        CMP #$FF
        BEQ @x
        DEX
        BNE @f
        DEY
        BNE @f
@x:     RTS

; othcard: sdsel = the other card
othcard:LDA sdsel
        EOR #$04
        STA sdsel
        RTS

; cardinit: complete initialisation of card sdsel, slow clock. C = 0 ready, fast clock.
; istep = 0 or $80 + step: 1 CMD0, 2 CMD8, 3 ACMD41, 4 CMD58, 5 CMD16
cardinit:
        LDA #0
        STA sclkm
        LDA sdsel
        STA SPIC
        LDX #12                 ; at least 80 clocks without chip select
        JSR clks
        JSR othcard             ; the other card into SPI mode, so that it keeps off the bus
        LDA #2
        STA tries
@o:     JSR gocmd0
        PHA
        JSR cdes
        PLA
        CMP #1
        BEQ @od
        DEC tries
        BNE @o
@od:    JSR othcard

        LDA #$81                ; ---- CMD0
        STA istep
        JSR flush
        LDA #32
        STA tries
@c0:    JSR gocmd0
        CMP #1
        BEQ @c8
        JSR cdes
        DEC tries
        BEQ @bad
        LDA tries
        CMP #16
        BNE @c0
        JSR csel                ; perhaps the card is in the middle of a transfer
        LDA #$4C
        JSR cmd0a
        JSR cdes
        LDX #12
        JSR clks
        JSR flush
        JMP @c0
@bad:   JSR cdes
        SEC
        RTS

@c8:    INC istep               ; ---- CMD8: 2.7-3.6 V, check pattern $AA
        LDA #3
        STA tries
@c8l:   LDA #0
        STA carg
        STA carg+1
        LDA #$01
        STA carg+2
        LDA #$AA
        STA carg+3
        LDA #$87
        STA ccrc
        LDA #$48
        JSR cmd
        STA r1cmd8
        CMP #1
        BNE @c8n
        JSR spff
        JSR spff
        JSR spff
        AND #$0F
        STA hx
        JSR spff
        CMP #$AA
        BNE @c8n
        LDA hx
        CMP #1
        BEQ @a41
@c8n:   JSR cdes
        JSR csel
        DEC tries
        BNE @c8l
        LDA r1cmd8              ; "illegal command" in the last try: version 1 card
        CMP #5
        BNE @bad

@a41:   INC istep               ; ---- ACMD41 with HCS until the card is ready, up to 3 s
        LDA #151
        JSR tmoset
@a41l:  LDA #$77                ; CMD55
        JSR cmd0a
        LDA #$40
        STA carg
        LDA #$69
        JSR cmd
        BEQ @c58
        JSR tmochk
        BNE @a41l
        BEQ @bad

@c58:   INC istep               ; ---- CMD58: CCS = block addresses
        LDA #$7A
        JSR cmd0a
        BNE @bad
        JSR spff
        PHA
        JSR spff
        JSR spff
        JSR spff
        PLA
        LDX #0
        AND #$40
        BNE @ccs
        INX
@ccs:   JSR cardno              ; mount knows better?
        LDA adrfix,Y
        BEQ @m
        TAX
        DEX
@m:     STX bytad
        INC istep               ; ---- CMD16 for byte addresses
        JSR setblk
        JNE @bad
        LDA #0
        STA istep
        LDA #2
        STA sclkm
        JSR cdes
        CLC
        RTS

; cardno: Y = 0 card 1, 1 card 2. A and X are kept
cardno: LDY sdsel
        BEQ @x
        LDY #1
@x:     RTS

; setblk: byte addresses: block length 512. Z = 1 OK. Chip select must be on
setblk: LDA bytad
        BEQ @x
        LDX #0
        STX carg
        STX carg+1
        STX carg+3
        LDA #$02
        STA carg+2
        LDA #$FF
        STA ccrc
        LDA #$50
        JSR cmd
@x:     RTS

; initsd: up to 3 initialisations about 250 ms apart; a card without any answer gets two.
; C = 0 OK. R1 of CMD8 -> D8B
initsd: LDA #3
        STA initn
@i:     JSR cardinit
        PHP
        LDA istep
        CMP #$81                ; CMD8 not reached
        BEQ @n8
        LDX D8I
        CPX #3
        BCS @n8
        LDA r1cmd8
        STA D8B,X
        INC D8I
@n8:    PLP
        BCC @x
        LDA istep
        CMP #$81
        BNE @t
        LDA r1last
        CMP #$FF
        BNE @t
        DEC initn
@t:     DEC initn
        BEQ @f
        BMI @f
        LDX #13
        JSR waitn
        JMP @i
@f:     SEC
@x:     RTS

; cmdlba: command A with the address of sector lba. C = 1: address too large for the card,
; otherwise A = R1 with flags
cmdlba: PHA
        LDA #$FF
        STA ccrc
        LDA bytad
        BNE @b
        LDX #3                  ; block number, high byte first
        LDY #0
@c:     LDA lba,Y
        STA carg,X
        INY
        DEX
        BPL @c
        BMI @go
@b:     LDA lba+3               ; byte address = lba * 512
        BNE @big
        STA carg+3
        LDA lba
        ASL A
        STA carg+2
        LDA lba+1
        ROL A
        STA carg+1
        LDA lba+2
        ROL A
        STA carg
        BCS @big
@go:    PLA
        JSR cmd
        CLC
        RTS
@big:   PLA
        SEC
        RTS

; ---- reading ------------------------------------------------------------------------
; rdsec: sector lba -> (dst). C = 0 OK. Up to 4 attempts, the card is initialised again
; between them; the first failure sets wrlock (no more writes).
rdsec:  LDA #0
        STA DGI
        STA D8I
        LDA #4
        STA readn
@try:   JSR rdone
        BCC @ok
        LDA probe               ; mount: wrong kind of address, not a bad card
        BEQ @err
        LDA aderr
        BNE @fail
@err:   LDA #1
        STA wrlock
@next:  DEC readn
        BEQ @fail
        LDX #4
        JSR waitn
        JSR initsd
        LDX DGI
        CPX #22
        BCS @nd
        LDA rdr1
        STA DGB,X
        LDA istep
        STA DGB+1,X
        LDA r1last
        STA DGB+2,X
        INX
        INX
        INX
        STX DGI
@nd:    LDA istep
        BEQ @try
        BNE @next               ; not ready: no command to this card
@fail:  SEC
        RTS
@ok:    LDX #3
@l:     LDA lba,X
        STA lastok,X
        DEX
        BPL @l
        CLC
        RTS

; rdone: one attempt. rdr1, rdtk, aderr = diagnosis
rdone:  LDA #2
        STA sclkm
        LDA #0
        STA rdtk
        STA aderr
        LDA #$40                ; if the address does not fit: like a parameter error
        STA rdr1
        JSR csel
        LDA #$51
        JSR cmdlba
        BCS @adr
        STA rdr1
        BNE @r1
        LDA #20                 ; data token within 300 ms
        JSR tmoset
@t:     JSR spff
        STA rdtk
        CMP #$FF
        BNE @tk
        JSR tmochk
        BNE @t
        BEQ @bad
@r1:    LDA rdr1                ; address or parameter error and nothing else
        AND #$9F
        BNE @bad
@adr:   INC aderr
@bad:   JSR cdes
        SEC
        RTS
@tk:    CMP #$FE
        BEQ @data
        AND #$F8                ; error token "out of range"
        CMP #$08
        BNE @bad
        BEQ @adr

@data:  STA SPICRC
        LDX #$FF
        STX SPID                ; from here on the next byte is always under way
        LDA pend
        BNE @pipe
        JSR rdpage
        INC dst+1
        JSR rdpage
        DEC dst+1
        JMP @crc
@pipe:  LDA #0
        STA pend
        JSR rdpipe
@crc:   BIT SPIC                ; first CRC byte is under way
        BMI @crc
        STX SPID
@c2:    BIT SPIC
        BMI @c2
        LDA SPICRC
        ORA SPICRC+1
        BNE @cbad
        JSR cdes
        CLC
        RTS
@cbad:  LDA #$C5
        STA rdtk
        BNE @bad

; rdpage: 256 bytes -> (dst). X = $FF. The next byte is started before the last one is stored
rdpage: LDY #0
@w1:    BIT SPIC
        BMI @w1
        LDA SPID
        STX SPID
        STA (dst),Y
        INY
@w2:    BIT SPIC
        BMI @w2
        LDA SPID
        STX SPID
        STA (dst),Y
        INY
@w3:    BIT SPIC
        BMI @w3
        LDA SPID
        STX SPID
        STA (dst),Y
        INY
@w4:    BIT SPIC
        BMI @w4
        LDA SPID
        STX SPID
        STA (dst),Y
        INY
        BNE @w1
        RTS

; rdpipe: 512 bytes -> BUF; while a byte comes in, the old byte at its place goes to the SRAM.
; Unrolled 8 times. The loop always runs to its end, so the old sector is complete even if the new one is bad.
rdpipe: LDY #0
@a:     LDA BUF,Y
@s1:    BIT SRS
        BMI @s1
        STA SRD
@w1:    BIT SPIC
        BMI @w1
        LDA SPID
        STX SPID
        STA BUF,Y
        LDA BUF+1,Y
@s2:    BIT SRS
        BMI @s2
        STA SRD
@w2:    BIT SPIC
        BMI @w2
        LDA SPID
        STX SPID
        STA BUF+1,Y
        LDA BUF+2,Y
@s3:    BIT SRS
        BMI @s3
        STA SRD
@w3:    BIT SPIC
        BMI @w3
        LDA SPID
        STX SPID
        STA BUF+2,Y
        LDA BUF+3,Y
@s4:    BIT SRS
        BMI @s4
        STA SRD
@w4:    BIT SPIC
        BMI @w4
        LDA SPID
        STX SPID
        STA BUF+3,Y
        LDA BUF+4,Y
@s5:    BIT SRS
        BMI @s5
        STA SRD
@w5:    BIT SPIC
        BMI @w5
        LDA SPID
        STX SPID
        STA BUF+4,Y
        LDA BUF+5,Y
@s6:    BIT SRS
        BMI @s6
        STA SRD
@w6:    BIT SPIC
        BMI @w6
        LDA SPID
        STX SPID
        STA BUF+5,Y
        LDA BUF+6,Y
@s7:    BIT SRS
        BMI @s7
        STA SRD
@w7:    BIT SPIC
        BMI @w7
        LDA SPID
        STX SPID
        STA BUF+6,Y
        LDA BUF+7,Y
@s8:    BIT SRS
        BMI @s8
        STA SRD
@w8:    BIT SPIC
        BMI @w8
        LDA SPID
        STX SPID
        STA BUF+7,Y
        TYA
        CLC
        ADC #8
        TAY
        JNE @a
@b:     LDA BUF+$100,Y
@s9:    BIT SRS
        BMI @s9
        STA SRD
@w9:    BIT SPIC
        BMI @w9
        LDA SPID
        STX SPID
        STA BUF+$100,Y
        LDA BUF+$100+1,Y
@s10:   BIT SRS
        BMI @s10
        STA SRD
@w10:   BIT SPIC
        BMI @w10
        LDA SPID
        STX SPID
        STA BUF+$100+1,Y
        LDA BUF+$100+2,Y
@s11:   BIT SRS
        BMI @s11
        STA SRD
@w11:   BIT SPIC
        BMI @w11
        LDA SPID
        STX SPID
        STA BUF+$100+2,Y
        LDA BUF+$100+3,Y
@s12:   BIT SRS
        BMI @s12
        STA SRD
@w12:   BIT SPIC
        BMI @w12
        LDA SPID
        STX SPID
        STA BUF+$100+3,Y
        LDA BUF+$100+4,Y
@s13:   BIT SRS
        BMI @s13
        STA SRD
@w13:   BIT SPIC
        BMI @w13
        LDA SPID
        STX SPID
        STA BUF+$100+4,Y
        LDA BUF+$100+5,Y
@s14:   BIT SRS
        BMI @s14
        STA SRD
@w14:   BIT SPIC
        BMI @w14
        LDA SPID
        STX SPID
        STA BUF+$100+5,Y
        LDA BUF+$100+6,Y
@s15:   BIT SRS
        BMI @s15
        STA SRD
@w15:   BIT SPIC
        BMI @w15
        LDA SPID
        STX SPID
        STA BUF+$100+6,Y
        LDA BUF+$100+7,Y
@s16:   BIT SRS
        BMI @s16
        STA SRD
@w16:   BIT SPIC
        BMI @w16
        LDA SPID
        STX SPID
        STA BUF+$100+7,Y
        TYA
        CLC
        ADC #8
        TAY
        JNE @b
        RTS

; ============================================================================
; FAT32: mount, cluster chains
; ============================================================================
; mount: card "want", if it does not answer the other one. C = 1: errc
mount:  LDA #0
        STA sdok
        STA probe
        STA pend
        LDA #3
        STA mntn
@again: LDA #0
        STA fvalid
        LDA want
        STA sdsel
        JSR initsd
        BCC @card
        JSR othcard
        JSR initsd
        BCC @card
        LDA want
        STA sdsel
        LDA #1
        STA errc
        SEC
        RTS
@card:  JSR mntvol
        BCC @ok
        LDA #1                  ; doubt about this card
        STA wrlock
        LDA errc
        CMP #4
        BCS @no
        DEC mntn
        BEQ @no
        LDX #13
        JSR waitn
        JMP @again
@no:    SEC
        RTS
@ok:    LDA #1
        STA sdok
        CLC
        RTS

sysmnt: LDA syssel
        STA want
        JSR mount
        BCS @x
        LDA sdsel               ; only the other card: not good enough
        CMP want
        BEQ @y
        SEC
@x:     RTS
@y:     CLC
        RTS

gamemnt:LDA sdcard
        ASL A
        ASL A
        STA want
        JMP mount

; mntvol: find the FAT32 volume of the card sdsel. C = 1: errc 2..5
mntvol: LDX #lba
        JSR zero4
        JSR setbuf
        LDA #2
        STA errc
        JSR rdsec
        JCS @x
        INC errc
        JSR sig55
        JNE @f
        LDA #0
        STA badb
        LDX #15                 ; partition table: valid if every status is 0 or $80
@cl:    STA ptab,X
        DEX
        BPL @cl
        LDA BUF+446
        ORA BUF+462
        ORA BUF+478
        ORA BUF+494
        AND #$7F
        BNE @p0
        LDX #0                  ; start sectors
        LDY #0
@pe:    LDA BUF+450,Y           ; type
        BEQ @pn
        LDA BUF+454,Y
        STA ptab,X
        LDA BUF+455,Y
        STA ptab+1,X
        LDA BUF+456,Y
        STA ptab+2,X
        LDA BUF+457,Y
        STA ptab+3,X
@pn:    TYA
        CLC
        ADC #16
        TAY
        TXA
        CLC
        ADC #4
        TAX
        CPX #16
        BNE @pe
@p0:    LDX #0
@pl:    STX pno
        LDY #0
@pc:    LDA ptab,X
        STA vlba,Y
        INX
        INY
        CPY #4
        BNE @pc
        LDA vlba
        ORA vlba+1
        ORA vlba+2
        ORA vlba+3
        BEQ @pz
        JSR tryvol
        BCC @x
        BNE @rd
@pz:    LDA pno
        CLC
        ADC #4
        TAX
        CPX #16
        BNE @pl
        LDX #vlba               ; no partition: volume from sector 0
        JSR zero4
        JSR tryvol
        BCC @x
        BNE @rd
        LDX #4
        LDA badb
        BEQ @e
        INX
@e:     STX errc
@f:     SEC
@x:     RTS
@rd:    LDA #2                  ; read error on the way
        STA errc
        SEC
        RTS

; sig55: Z = 1 if BUF ends with $55 $AA
sig55:  LDA BUF+510
        CMP #$55
        BNE @x
        LDA BUF+511
        CMP #$AA
@x:     RTS

; tryvol: FAT32 volume at vlba? C = 0 yes, everything set. C = 1: A = 0 no, 1 read error.
; Some cards report the wrong kind of address, so the other kind is tried too.
tryvol: JSR rdboot
        BCC @fat
        CMP #1
        BEQ @err
        JSR flip                ; no boot sector here: other addresses?
        BCS @no
        JSR rdboot
        BCC @fat
        JSR unflip
@no:    LDA #0
        SEC
        RTS
@err:   LDA #1                  ; (sets Z too)
        SEC
        RTS
@fat:   JSR rdfat0              ; the FAT must be where the boot sector says
        BCC @ok
        CMP #1
        BEQ @err
        JSR flip                ; (sector 0 looks the same with both kinds of address)
        BCS @odd
        JSR rdfat0
        BCC @ok
        JSR unflip
@odd:   LDA #1                  ; strange FAT: reading only
        STA wrlock
@ok:    CLC
        RTS

; flip: other kind of address for this card, remembered in adrfix. C = 1 not possible
flip:   JSR cardno
        LDA adrfix,Y
        STA adold
        LDX #2
        LDA bytad
        BEQ @s
        DEX
@s:     TXA
        STA adrfix,Y
        DEX
        STX bytad
        JSR csel
        JSR setblk
        PHP
        JSR cdes
        PLP
        BEQ @ok
        JSR unflip
        SEC
        RTS
@ok:    CLC
        RTS
unflip: JSR cardno
        LDA adold
        STA adrfix,Y
        LDA bytad
        EOR #1
        STA bytad
        RTS

; rdprobe: sector lba -> BUF. C = 1: A = 1 read error, 0 address refused
rdprobe:JSR setbuf
        LDA #1
        STA probe
        JSR rdsec
        LDA #0
        STA probe
        BCC @x
        LDA aderr
        EOR #1
        SEC
@x:     RTS

; rdfat0: first FAT sector: entry 0 = media byte, all other bits set? C = 1: A = 1 read error, 0 no
rdfat0: LDX #lba
        LDY #fatlba
        JSR mov4
        JSR rdprobe
        BCS @x
        LDA BUF+3
        AND #$0F
        CMP #$0F
        BNE @no
        LDA BUF+1
        AND BUF+2
        CMP #$FF
        BNE @no
        LDA BUF
        CMP media
        BNE @no
        CLC
@x:     RTS
@no:    LDA #0
        SEC
        RTS

; rdboot: read and check the boot sector at vlba, compute the layout.
; C = 1: A = 1 read error, 0 not a FAT32 volume (badb: FAT32, but the BPB is wrong)
rdboot: LDX #lba
        LDY #vlba
        JSR mov4
        JSR rdprobe
        BCS @x0
        JSR sig55
        BNE @no
        LDA BUF                 ; jump instruction
        CMP #$EB
        BEQ @j
        CMP #$E9
        BNE @no
@j:     LDA BUF+17              ; FAT32: no root directory entries, no 16-bit FAT size
        ORA BUF+18
        ORA BUF+22
        ORA BUF+23
        BNE @no
        LDA BUF+36
        ORA BUF+37
        ORA BUF+38
        BNE @bpb
@no:    LDA #0
        SEC
@x0:    RTS
@badj:  JMP @bad

@bpb:   LDA BUF+39              ; sectors per FAT below 2^24
        ORA BUF+11              ; 512 bytes per sector
        ORA BUF+42              ; version 0.0
        ORA BUF+43
        BNE @badj
        LDA BUF+12
        CMP #2
        BNE @badj
        LDA BUF+16
        STA nfat
        BEQ @badj
        LDA BUF+14
        STA resv
        ORA BUF+15
        BEQ @badj
        LDA BUF+15
        STA resv+1
        LDA BUF+48
        STA fsinfo
        LDA BUF+49
        STA fsinfo+1
        LDA BUF+21
        STA media
        LDA BUF+13              ; sectors per cluster: exactly one bit
        STA spc
        BEQ @badj
        LDX #$FF
@sh:    INX
        LSR A
        BCC @sh
        BNE @badj
        STX spcsh
        LDX #3
@sz:    LDA BUF+36,X
        STA fatsz,X
        LDA BUF+44,X
        STA rootc,X
        LDA BUF+32,X
        STA volend,X            ; for now: size of the volume
        DEX
        BPL @sz
        LDA resv                ; datlba = reserved + FATs
        STA datlba
        LDA resv+1
        STA datlba+1
        LDA #0
        STA datlba+2
        STA datlba+3
        LDA nfat
        STA cnt
        LDX #datlba
        LDY #fatsz
@af:    JSR add4
        JCS @badj
        DEC cnt
        BNE @af
        LDX #maxcl              ; clusters = (size - datlba) >> spcsh
        LDY #volend
        JSR mov4
        LDY #datlba
        JSR sub4
        JCC @bad
        LDX spcsh
        BEQ @ns
@sr:    LSR maxcl+3
        ROR maxcl+2
        ROR maxcl+1
        ROR maxcl
        DEX
        BNE @sr
@ns:    LDA #2                  ; first number that does not exist = clusters + 2 ...
        STA wa
        LDA #0
        STA wa+1
        STA wa+2
        STA wa+3
        LDX #maxcl
        LDY #wa
        JSR add4
        LDA fatsz               ; ... but not more than the FAT has entries: size * 128
        STA wa+1
        LDA fatsz+1
        STA wa+2
        LDA fatsz+2
        STA wa+3
        LDA #0
        STA wa
        LSR wa+3
        ROR wa+2
        ROR wa+1
        ROR wa
        JSR cmp4                ; X = maxcl, Y = wa
        BCC @fits
        JSR mov4
@fits:  LDA maxcl+3             ; 28-bit numbers, $FFFFFF7 = bad cluster
        CMP #$0F
        BCS @bad
        LDX #volend             ; relative -> absolute
        LDY #vlba
        JSR add4
        BCS @bad
        LDX #datlba
        JSR add4
        LDX #fatlba
        JSR mov4
        LDA resv
        STA wa
        LDA resv+1
        STA wa+1
        LDA #0
        STA wa+2
        STA wa+3
        LDY #wa
        JSR add4
        LDA BUF+40              ; FATs not mirrored: only one of them is valid
        AND #$80
        STA onefat
        BEQ @mir
        LDA BUF+40
        AND #$0F
        CMP nfat
        BCS @bad
        STA cnt
        LDX #fatlba
        LDY #fatsz
@an:    DEC cnt
        BMI @mir
        JSR add4
        JMP @an
@mir:   LDX #clus               ; the root directory must exist
        LDY #rootc
        JSR mov4
        JSR chkcl
        BCS @bad
        RTS                     ; C = 0
@bad:   LDA #1
        STA badb
        LDA #0
        SEC
        RTS

setbuf: LDA #<BUF
        STA dst
        LDA #>BUF
        STA dst+1
        RTS

; chkcl: C = 0 if cluster clus exists (2 .. maxcl - 1)
chkcl:  LDA clus+1
        ORA clus+2
        ORA clus+3
        BNE @h
        LDA clus
        CMP #2
        BCS @h
        SEC
        RTS
@h:     LDX #clus
        LDY #maxcl
        JMP cmp4

; c2lba: lba = first sector of cluster clus. A cluster that does not exist: C = 1, lba = 0 (harmless
; to read) and no more writes
c2lba:  JSR chkcl
        BCC @ok
        LDX #lba
        JSR zero4
        LDA #1
        STA wrlock
        SEC
        RTS
@ok:    SEC
        LDA clus
        SBC #2
        STA lba
        LDA clus+1
        SBC #0
        STA lba+1
        LDA clus+2
        SBC #0
        STA lba+2
        LDA clus+3
        SBC #0
        STA lba+3
        LDX spcsh
        BEQ @n
@s:     ASL lba
        ROL lba+1
        ROL lba+2
        ROL lba+3
        DEX
        BNE @s
@n:     LDX #lba
        LDY #datlba
        JSR add4
        CLC
        RTS

; fatent: fentp = FAT entry of cluster clus in FATBUF, lba = its sector. C = 1 read error.
; dst is kept
fatent: LDA clus                ; sector = fatlba + clus / 128
        ASL A
        LDA clus+1
        ROL A
        STA lba
        LDA clus+2
        ROL A
        STA lba+1
        LDA clus+3
        ROL A
        STA lba+2
        LDA #0
        ROL A
        STA lba+3
        LDX #lba
        LDY #fatlba
        JSR add4
        LDA clus                ; offset = (clus & 127) * 4
        ASL A
        ASL A
        STA fentp
        LDA #>FATBUF
        ADC #0
        STA fentp+1
        LDA fvalid
        BEQ @rd
        LDX #3
@c:     LDA lba,X
        CMP flba,X
        BNE @rd
        DEX
        BPL @c
        CLC
        RTS
@rd:    LDA #0
        STA fvalid
        LDA dst
        PHA
        LDA dst+1
        PHA
        LDA #<FATBUF
        STA dst
        LDA #>FATBUF
        STA dst+1
        JSR rdsec
        PLA
        STA dst+1
        PLA
        STA dst
        BCS @x
        LDX #flba
        LDY #lba
        JSR mov4
        INC fvalid
@x:     RTS

; nextcl: clus = next cluster of the chain. C = 1: A = 0 end of the chain, 1 read error or
; damaged chain (no more writes then). Changes lba
nextcl: JSR fatent
        BCS @err
        LDY #3
@g:     LDA (fentp),Y
        STA clus,Y
        DEY
        BPL @g
        LDA clus+3
        AND #$0F
        STA clus+3
        JSR chkcl
        BCC @x
        LDA clus+3              ; $FFFFFF8 .. $FFFFFFF
        CMP #$0F
        BNE @bad
        LDA clus+2
        AND clus+1
        CMP #$FF
        BNE @bad
        LDA clus
        CMP #$F8
        BCC @bad
        LDA #0
        SEC
@x:     RTS
@bad:   LDA #1
        STA wrlock
@err:   LDA #1
        SEC
        RTS

; ============================================================================
; Directories
; ============================================================================
; diropen: start reading directory clus (0 = root). C = 1 error.
; dirnext: dp = next 32-byte entry in BUF, lba = its sector (must not be changed in between).
;          C = 1: A = 0 end of the cluster chain, 1 error
diropen:LDA clus
        ORA clus+1
        ORA clus+2
        ORA clus+3
        BNE @c
        LDX #clus
        LDY #rootc
        JSR mov4
@c:     LDA #0
        STA dsn
        STA dcnt
        STA dcnt+1
        JSR c2lba
        BCS direrr
dirrd:  JSR setbuf
        JSR rdsec
        BCS direrr
        LDA #<(BUF-32)
        STA dp
        LDA #>(BUF-32)
        STA dp+1
        RTS                     ; C = 0
direrr: LDA #1
        SEC
        RTS

dirnext:LDA dp
        CLC
        ADC #32
        STA dp
        BCC @p
        INC dp+1
@p:     LDA dp+1
        CMP #>(BUF+$200)
        BCS @sec
        RTS                     ; C = 0
@sec:   INC dcnt                ; a directory has at most 65536 entries = 4096 sectors
        BNE @n
        INC dcnt+1
@n:     LDA dcnt+1
        CMP #$10
        BCS @loop
        INC dsn
        LDA dsn
        CMP spc
        BNE @same
        LDA #0
        STA dsn
        JSR nextcl
        BCS @x                  ; A = 0 end, 1 error
        JSR c2lba
        BCS direrr
        BCC @rd
@same:  LDX #lba
        JSR inc4
@rd:    JSR dirrd
        BCC dirnext
@x:     RTS
@loop:  LDA #1
        STA wrlock
        SEC
        RTS

; dirfile: next file or directory of the directory (no volume label, nothing deleted), its
; long name is in LNB if lfnok = 1. C = 1: A = 0 no more entries, 1 error
dirfile:JSR dirnext
        BCS @x
        LDY #0
        LDA (dp),Y
        BEQ @end                ; never used: end of the directory
        CMP #$E5
        BEQ @drop
        LDY #11
        LDA (dp),Y
        AND #$3F
        CMP #$0F
        BEQ @long
        AND #$08
        BNE @drop
        LDA lfnok               ; long name complete and for this entry?
        BEQ @yes
        LDA lseq
        CMP #1
        BNE @nol
        LDY #0                  ; checksum: rotate right, add
        TYA
@cs:    LSR A
        BCC @c0
        ORA #$80                ; C = 1
        CLC
@c0:    ADC (dp),Y
        INY
        CPY #11
        BNE @cs
        CMP lsum
        BNE @nol
        LDA LNB
        BNE @yes
@nol:   LDA #0
        STA lfnok
@yes:   CLC
@x:     RTS
@end:   LDA #0
        SEC
        RTS
@drop:  LDA #0
        STA lfnok
        BEQ dirfile
@long:  JSR lfnpart
        JMP dirfile

; lfnpart: long name entry (dp) -> LNB. They stand before the 8.3 entry, last part first
lfnpart:LDY #0
        LDA (dp),Y
        TAX
        AND #$40
        BEQ @more
        LDY #31                 ; start of a new name
        LDA #0
@z:     STA LNB,Y
        DEY
        BPL @z
        LDY #13
        LDA (dp),Y
        STA lsum
        TXA
        AND #$3F
        STA lseq
        BEQ @bad
        CMP #21
        BCS @bad
        LDA #1
        STA lfnok
        BNE @take
@more:  LDA lfnok
        BEQ @x
        DEC lseq
        BEQ @bad
        CPX lseq
        BNE @bad
        LDY #13
        LDA (dp),Y
        CMP lsum
        BEQ @take
@bad:   LDA #0
        STA lfnok
@x:     RTS
@take:  LDX lseq                ; position (lseq - 1) * 13
        CPX #4
        BCS @x                  ; behind the 30 characters shown
        LDA lfnpos-1,X
        TAX
        LDA #0
        STA cnt
@ch:    LDY cnt
        LDA lfnofs,Y
        TAY
        LDA (dp),Y              ; UTF-16 character
        STA hx
        INY
        LDA (dp),Y
        BNE @q
        LDA hx
        BEQ @x                  ; end of the name
        CMP #$20
        BCC @q
        CMP #$7F
        BCC @st
@q:     LDA #'?'
@st:    CPX #30
        BCS @x
        STA LNB,X
        INX
        INC cnt
        LDA cnt
        CMP #13
        BNE @ch
        RTS
lfnpos: .byte 0,13,26
lfnofs: .byte 1,3,5,7,9, 14,16,18,20,22,24, 28,30

; tabent: directory entry (dp) -> (ptr2) in table format
tabent: LDY #31
        LDA #0
@z:     STA (ptr2),Y
        DEY
        CPY #19
        BNE @z
        LDY #10
@n:     LDA (dp),Y
        STA (ptr2),Y
        DEY
        BPL @n
        LDY #11
        LDA (dp),Y
        AND #$3F
        STA (ptr2),Y
        LDX #0
@f:     LDY tabsrc,X
        LDA (dp),Y
        PHA
        TXA
        CLC
        ADC #12
        TAY
        PLA
        CPX #3
        BNE @s
        AND #$0F                ; cluster numbers have 28 bits
@s:     STA (ptr2),Y
        INX
        CPX #8
        BNE @f
        RTS
tabsrc: .byte 26,27,20,21, 28,29,30,31

; dispnam: display name of the entry (dp) -> (lp): long name or NAME.EXT
dispnam:LDA lfnok
        BEQ @short
        LDY #31
@l:     LDA LNB,Y
        STA (lp),Y
        DEY
        BPL @l
        RTS
@short: LDX #0                  ; X = position in the display name
        LDY #0
@n:     LDA (dp),Y
        CMP #' '
        BEQ @e
        JSR @put
        INY
        CPY #8
        BNE @n
@e:     LDY #8
        LDA (dp),Y
        CMP #' '
        BEQ @z
        LDA #'.'
        JSR @put
@x:     LDA (dp),Y
        CMP #' '
        BEQ @z
        JSR @put
        INY
        CPY #11
        BNE @x
@z:     TXA
        TAY
        LDA #0
        STA (lp),Y
        RTS
@put:   CMP #$20                ; A -> position X
        BCC @q
        CMP #$7F
        BCC @ok
@q:     LDA #'?'
@ok:    STY cnt
        STA hx
        TXA
        TAY
        LDA hx
        STA (lp),Y
        INX
        LDY cnt
        RTS

; isname: Z = 1 if the entry (dp) has the 11-character name at (p3)
isname: LDY #10
@c:     LDA (dp),Y
        CMP (p3),Y
        BNE @x
        DEY
        BPL @c
        LDA #0
@x:     RTS

; findin: look in directory clus for the name at (p3). A = 1 directory: clus = its cluster;
; A = 3 file: FENT, FLFN, FDLBA, FDPTR. C = 0 found
findin: STA fkind
        LDA #0
        STA lfnok
        JSR diropen
        BCS @x
@n:     JSR dirfile
        BCS @x
        JSR isname
        BNE @n
        LDY #11
        LDA (dp),Y
        AND #$10
        BEQ @file
        LDA fkind
        CMP #1
        BNE @n
        LDY #26
        LDA (dp),Y
        STA clus
        INY
        LDA (dp),Y
        STA clus+1
        LDY #20
        LDA (dp),Y
        STA clus+2
        INY
        LDA (dp),Y
        AND #$0F
        STA clus+3
        CLC
@x:     RTS
@file:  LDA fkind
        CMP #3
        BNE @n
        LDA #<FENT
        STA ptr2
        LDA #>FENT
        STA ptr2+1
        JSR tabent
        LDA #<FLFN
        STA lp
        LDA #>FLFN
        STA lp+1
        JSR dispnam
        LDX #3
@l:     LDA lba,X
        STA FDLBA,X
        DEX
        BPL @l
        LDA dp
        STA FDPTR
        LDA dp+1
        STA FDPTR+1
        CLC
        RTS

; finddir: clus = /ATARI, C = 0; not there: the root directory, C = 1
finddir:LDX #clus
        LDY #rootc
        JSR mov4
        LDA #<dirname
        STA p3
        LDA #>dirname
        STA p3+1
        LDA #1
        JSR findin
        BCC @x
        LDX #clus
        LDY #rootc
        JSR mov4
        SEC
@x:     RTS

; scandir: list directory dirc
scandir:LDA #0
        STA nfiles
        LDX #3
@c:     LDA dirc,X
        STA clus,X
        DEX
        BPL @c
        LDA #0
        STA tmp
        LDX #31                 ; entry 0: eject / no cartridge / built-in ROM
@e:     LDA ent_eject,X
        LDY ftype
        CPY #6
        BNE @e1
        LDA ent_bi,X
@e1:    STA TAB,X
        DEX
        BPL @e
        LDA #0
        STA lfnok
        JSR lfnraw              ; display name of entry 0
        LDX #<s_eject
        LDY #>s_eject
        LDA ftype
        CMP #6
        BNE @e2
        LDX #<s_bin
        LDY #>s_bin
@e2:    STX ptr
        STY ptr+1
        LDY #0
@e3:    LDA (ptr),Y
        STA (lp),Y
        BEQ @e4
        INY
        BNE @e3
@e4:    INC nfiles
        JSR walkdir
        JMP sortdir

; sortdir: IDX = list order: entry 0 first, then directories, then files, by name
; (insertion sort of the index, case ignored)
sortdir:LDX #0
@i:     TXA
        STA IDX,X
        INX
        CPX nfiles
        BNE @i
        LDA #2
        STA si
@o:     LDA si
        CMP nfiles
        BCS @x
        TAX
        LDA IDX,X
        STA skey
        STX sj
@in:    LDX sj
        CPX #1
        BEQ @put
        LDA IDX-1,X
        JSR before
        BCC @put
        LDX sj
        LDA IDX-1,X
        STA IDX,X
        DEC sj
        JMP @in
@put:   LDX sj
        LDA skey
        STA IDX,X
        INC si
        JMP @o
@x:     RTS

; before: entry skey before entry A? C=1 yes
before: STA sb
        JSR isdir
        STA sbd
        LDA skey
        JSR isdir
        CMP sbd
        BEQ @nm
        RTS                     ; directory ($10) before file (0): C from the compare
@nm:    LDA sb
        JSR lfnraw
        LDA lp
        STA lq
        LDA lp+1
        STA lq+1
        LDA skey
        JSR lfnraw
        LDY #0
@c:     LDA (lp),Y
        JSR upc
        STA sc
        LDA (lq),Y
        JSR upc
        CMP sc                  ; other >= key: C=1
        BNE @d
        CMP #0
        BEQ @eq
        INY
        CPY #32
        BNE @c
@eq:    CLC
@d:     RTS

; isdir: A = $10 if file table entry A (raw) is a directory, else 0
isdir:  JSR entptr2
        LDY #11
        LDA (ptr2),Y
        AND #$10
        RTS

; File table and display names, 32 bytes per entry. X and Y are kept.
; entptr: ptr = entry at list position A; entptr2: ptr2 = entry number A
entptr: JSR idxa
        JSR mul32
        STA ptr
        LDA hx
        CLC
        ADC #>TAB
        STA ptr+1
        RTS
entptr2:JSR mul32
        STA ptr2
        LDA hx
        CLC
        ADC #>TAB
        STA ptr2+1
        RTS
; lfnptr: lp = display name at list position A; lfnraw: lp = display name of entry number A
lfnptr: JSR idxa
lfnraw: JSR mul32
        STA lp
        LDA hx
        CLC
        ADC #>LFNTAB
        STA lp+1
        RTS
idxa:   STX sx
        TAX
        LDA IDX,X
        LDX sx
        RTS
; mul32: A * 32 -> hx (high), A (low)
mul32:  PHA
        LSR A
        LSR A
        LSR A
        STA hx
        PLA
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        RTS

; name8: N8 = first 8 characters of the display name of the selected file (screen codes)
name8:  LDA fsel
        JSR lfnptr
        LDY #0
@c:     LDA (lp),Y
        BEQ @p
        JSR asc2scr
        STA N8,Y
        INY
        CPY #8
        BNE @c
        RTS
@p:     LDA #' '
@f:     STA N8,Y
        INY
        CPY #8
        BNE @f
        RTS

; walkdir: append the directories and the files for list ftype in directory clus to the table
walkdir:JSR diropen
        BCS @x
@n:     LDA nfiles
        CMP #MAXF
        BCS @x
        JSR dirfile
        BCS @x
        LDY #11
        LDA (dp),Y
        AND #$06                ; hidden, system
        BNE @n
        LDA (dp),Y
        AND #$10
        BEQ @file
        LDY #0                  ; directory: not "."
        LDA (dp),Y
        CMP #'.'
        BNE @add
        INY
        LDA (dp),Y
        CMP #'.'
        BNE @n
        BEQ @add
@file:  JSR extok
        BCC @n
@add:   LDA nfiles
        JSR entptr2
        JSR tabent
        LDA nfiles
        JSR lfnraw
        JSR dispnam
        INC nfiles
        BNE @n
@x:     RTS

; extok: C = 1 if the extension of the entry (dp) belongs to the list ftype
extok:  LDX #0
        STX cnt
@t:     LDY #8
@c:     LDA (dp),Y
        CMP exts,X
        BNE @nx
        INX
        INY
        CPY #11
        BNE @c
        LDX ftype               ; known: bit cnt of the mask
        LDA extmask,X
        LDX cnt
@s:     LSR A
        DEX
        BPL @s
        RTS
@nx:    INC cnt
        LDA cnt
        ASL A
        ADC cnt
        TAX
        CPX #18
        BNE @t
        CLC
        RTS
; bits: 0 ATR, 1 CAR, 2 ROM, 3 BIN, 4 XEX, 5 CAS
extmask:.byte $11,$11,$11,$11,$0E,$20,$0C

; ============================================================================
; File selection (ftype). C=1: cartridge loaded (menu closes)
; ============================================================================
browse: JSR cls
        LDX #<m_sd
        LDY #>m_sd
        JSR prints
        JSR setcat              ; all lists: card of the menu item SD CARD
        JSR gamemnt
        BCC @mj
        LDA #14
        STA row
        JSR rowptr
        LDY #20
        LDA errc
        JSR hexbyte
        LDX #<m_sderr
        LDY #>m_sderr
        JSR msg
        CLC
        RTS
@mj:    JSR setcat
        LDA #0
        STA pchg
        LDA catk                ; remembered directory of this kind of list?
        ASL A
        ASL A
        TAX
        LDA CATCL,X
        ORA CATCL+1,X
        ORA CATCL+2,X
        ORA CATCL+3,X
        BEQ @def
        LDY #0
@rc:    LDA CATCL,X
        STA dirc,Y
        INX
        INY
        CPY #4
        BNE @rc
        LDA #1
        STA keepsel
        BNE @rescan
@def:   JSR finddir             ; default: /ATARI (or the root)
        LDY #0
        LDA #'/'
        STA (pathp),Y
        INY
        BCS @d1
        LDX #0
@an:    LDA dirname,X
        CMP #' '
        BEQ @d1
        STA (pathp),Y
        INY
        INX
        CPX #8
        BNE @an
@d1:    LDA #0
        STA (pathp),Y
        LDA ftype               ; OS / BASIC: start in /ATARI/ROMS if it is there
        CMP #6
        BNE @dd
        JSR romdir
        BCS @dd
        LDA #<n_roms
        STA ptr
        LDA #>n_roms
        STA ptr+1
        JSR pathadd
@dd:    LDA #0                  ; default directory: no change to save
        STA pchg
        LDX #3
@dc:    LDA clus,X
        STA dirc,X
        DEX
        BPL @dc
@rescan:JSR cls
        LDX #<m_sd
        LDY #>m_sd
        JSR prints
        JSR scandir
        LDA #0
        STA fsel
        STA ftop
        LDA keepsel             ; back in the remembered directory: old cursor
        BEQ @ks
        LDA #0
        STA keepsel
        LDX catk
        LDA CATSEL,X
        CMP nfiles
        BCS @ks
        STA fsel
@ks:    JSR rawinp
        STA inp_prev
@draw:  JSR fixtop
        JSR drawlist
@loop:  JSR waitfr
        JSR getinp
        BEQ @loop
        CMP #1
        BNE @d
        LDA fsel
        BEQ @loop
        DEC fsel
        JMP @draw
@d:     CMP #2
        BNE @pl
        LDX fsel
        INX
        CPX nfiles
        BCS @loop
        STX fsel
        JMP @draw
@pl:    CMP #5                  ; page up
        BNE @pr
        LDA fsel
        SEC
        SBC #12
        BCS @p1
        LDA #0
@p1:    STA fsel
        JMP @draw
@pr:    CMP #6                  ; page down
        BNE @s
        LDA fsel
        CLC
        ADC #12
        BCS @p2
        CMP nfiles
        BCC @p3
@p2:    LDX nfiles
        DEX
        TXA
@p3:    STA fsel
        JMP @draw
@s:     CMP #3
        BEQ @go
        CMP #7
        BEQ @go
        CMP #4
        BNE @loop
        JSR catsave
        CLC
        RTS
@go:    LDA fsel
        JSR entptr
        LDY #11
        LDA (ptr),Y
        CMP #$FF
        BEQ @ej
        AND #$10
        BEQ @fl
        JSR pathadd             ; directory: path + name (".." = up)
        LDA fsel
        JSR entptr
        LDY #12                 ; enter (cluster 0 = root)
        LDX #0
@ec:    LDA (ptr),Y
        STA dirc,X
        INY
        INX
        CPX #4
        BNE @ec
        LDA dirc
        ORA dirc+1
        ORA dirc+2
        ORA dirc+3
        BNE @rs
        LDX #3
@rt:    LDA rootc,X
        STA dirc,X
        DEX
        BPL @rt
@rs:    JMP @rescan
@ej:    JSR catsave
        JMP @eject
@fl:    JSR catsave
        JMP @file
@eject: LDA ftype
        CMP #6
        BNE @nrb
        JMP rombi
@nrb:   CMP #5
        BNE @nec
        JSR teject
        CLC
        RTS
@nec:   CMP #4
        BEQ @ecart
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA #0
        STA DRV,X
        CLC
        RTS
@ecart: LDA #0
        STA cart_sh
        LDA #1
        STA dirty
        CLC
        RTS
@file:  LDA ftype
        CMP #6
        BNE @nfr
        JMP loadrom
@nfr:   CMP #5
        BNE @nfc
        JMP loadcas
@nfc:   CMP #4
        BEQ @lc
        JMP loadatr
@lc:    JMP loadcart

; setcat: cat = kind of list (ftype 0-3 disks, 4 cartridge, 5 cassette, 6 ROM), pathp
setcat: LDA ftype
        CMP #4
        BCC @d
        SEC
        SBC #3
        BNE @s
@d:     LDA #0
@s:     STA cat
        LDX sdcard              ; lists of card 2: catk 4..7
        BEQ @k
        ORA #4
@k:     STA catk
; kptr: pathp = path of catk (64 bytes each)
kptr:   LDA catk
        AND #3
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        STA pathp
        LDA catk
        CMP #4
        LDA #>CATPATH
        BCC @h
        LDA #>CATP2
@h:     STA pathp+1
        RTS

; catsave: leaving the list: remember directory and cursor; new directory -> SETUP.CFG
catsave:LDA catk
        ASL A
        ASL A
        TAX
        LDY #0
@c:     LDA dirc,Y
        STA CATCL,X
        INX
        INY
        CPY #4
        BNE @c
        LDX catk
        LDA fsel
        STA CATSEL,X
        LDA pchg
        BEQ @x
        STA cfgchg
@x:     RTS

; pathadd: path (pathp) + "/" + name of the directory entry (ptr); ".." removes the last part
pathadd:LDA #1
        STA pchg
        LDY #0                  ; end of the path
@e:     LDA (pathp),Y
        BEQ @end
        INY
        CPY #63
        BNE @e
@end:   STY pi
        LDY #0
        LDA (ptr),Y
        CMP #'.'
        BEQ @up
        LDA pi                  ; "/" only: no second "/"
        CMP #1
        BNE @sl
        DEC pi
@sl:    LDA #'/'
        JSR @put
        LDY #0
@n:     LDA (ptr),Y
        CMP #' '
        BEQ @ex
        JSR @put
        INY
        CPY #8
        BNE @n
@ex:    LDY #8
        LDA (ptr),Y
        CMP #' '
        BEQ @z
        LDA #'.'
        JSR @put
@xl:    LDA (ptr),Y
        CMP #' '
        BEQ @z
        JSR @put
        INY
        CPY #11
        BNE @xl
@z:     LDA #0
        LDY pi
        CPY #63
        BCS @long
        STA (pathp),Y
        RTS
@long:  LDY #0                  ; too deep to remember: default directory
        STA (pathp),Y
        RTS
@put:   STY lfx                 ; A -> path[pi++] (stops at 63)
        LDY pi
        CPY #63
        BCS @p1
        STA (pathp),Y
        INC pi
@p1:    LDY lfx
        RTS
@up:    LDY pi                  ; "..": cut at the last "/"
@u:     DEY
        BMI @root
        LDA (pathp),Y
        CMP #'/'
        BNE @u
        TYA
        BEQ @root
        LDA #0
        STA (pathp),Y
        RTS
@root:  LDY #0                  ; back to the root: "/"
        LDA #'/'
        STA (pathp),Y
        INY
        LDA #0
        STA (pathp),Y
        RTS

; catinit: remembered paths (SETUP.CFG) -> directory clusters; unknown path -> default.
; Lists of card 1, then of card 2 (each card mounted only if one of its paths is set)
catinit:LDA #0
        JSR cicard
        LDA #4
; cicard: A = 0 card 1 (catk 0..3) / 4 card 2 (catk 4..7)
cicard: STA want
        CLC
        ADC #3
        STA catk
@any:   JSR kptr
        LDY #0
        LDA (pathp),Y
        BNE @mnt
        DEC catk
        LDA catk
        AND #3
        CMP #3
        BNE @any
        RTS                     ; no path set for this card
@mnt:   JSR mount
        BCS @x
        LDA sdsel               ; only the other card answered: keep the paths
        CMP want
        BNE @x
        LDA want
        CLC
        ADC #3
        STA catk
@l:     JSR cires
        DEC catk
        LDA catk
        AND #3
        CMP #3
        BNE @l
@x:     RTS

; cires: path of catk -> CATCL[catk]; not found -> path cleared (default directory)
cires:  JSR kptr
        LDY #0
        LDA (pathp),Y
        BEQ @x
        JSR resolve
        BCC @ok
        LDA #0
        TAY
        STA (pathp),Y
@x:     RTS
@ok:    LDA catk
        ASL A
        ASL A
        TAX
        LDY #0
@c:     LDA clus,Y
        STA CATCL,X
        INX
        INY
        CPY #4
        BNE @c
        RTS

; resolve: path (pathp) -> clus. C=0 ok
resolve:LDX #3
@r:     LDA rootc,X
        STA clus,X
        DEX
        BPL @r
        LDA #0
        STA pi
@part:  LDY pi                  ; skip "/"
        LDA (pathp),Y
        BEQ @ok
        CMP #'/'
        BNE @nm
        INC pi
        BNE @part
@nm:    LDX #10                 ; part -> NAME11 (8.3, spaces)
        LDA #' '
@f:     STA NAME11,X
        DEX
        BPL @f
        LDX #0
@n:     LDY pi
        LDA (pathp),Y
        BEQ @fd
        CMP #'/'
        BEQ @fd
        INC pi
        CMP #'.'
        BEQ @dot
        CPX #11
        BCS @bad
        STA NAME11,X
        INX
        BNE @n
@dot:   LDX #8
        BNE @n
@fd:    LDA #<NAME11
        STA p3
        LDA #>NAME11
        STA p3+1
        LDA #1
        JSR findin
        BCC @part
@bad:   SEC
        RTS
@ok:    CLC
        RTS

; fixtop: ftop <= fsel <= ftop + 12
fixtop: LDA fsel
        CMP ftop
        BCS @a
        STA ftop
@a:     SEC
        SBC #12
        BCC @x
        CMP ftop
        BCC @x
        STA ftop
@x:     RTS

; drawlist: title, 13 display names, cursor
drawlist:
        LDA ftop                ; same part of the list: only move the cursor
        CMP lshown
        BNE @all
        LDA lcur
        JSR rowadr
        JSR invline
        JSR @cursor
        JSR rowadr
        JMP invline
@cursor:LDA fsel                ; lcur = row of the cursor
        SEC
        SBC ftop
        CLC
        ADC #2
        STA lcur
        RTS
@all:   STA lshown
        JSR @cursor
        LDA #0
        STA mrow
        JSR clrline
        LDX #<m_ltitle
        LDY #>m_ltitle
        JSR prints
        LDA ftype               ; top left: drive or kind of file
        CMP #4
        BCS @kind
        ADC #'1'                ; C = 0
        STA SCR+2
        LDA #'D'-64
        STA SCR+1
        LDA #':'
        STA SCR+3
        BNE @rows
@kind:  SBC #4                  ; C = 1
        ASL A
        ASL A
        TAX
        LDY #0
@k:     LDA m_cart,X            ; m_cart, m_cas, m_rom: 4 characters each
        STA SCR+1,Y
        INX
        INY
        CPY #4
        BNE @k
@rows:  LDA #2
        STA mrow
@row:   JSR clrline
        LDA mrow
        SEC
        SBC #2
        CLC
        ADC ftop
        CMP nfiles
        BCS @next
        STA cnt
        JSR lfnptr
        LDY #0
@c:     LDA (lp),Y
        BEQ @e
        JSR asc2scr
        INY                     ; from column 1
        STA (ptr2),Y
        CPY #30
        BNE @c
@e:     TYA
        PHA                     ; length
        LDA cnt
        JSR entptr
        LDY #11
        LDA (ptr),Y
        TAX
        PLA
        TAY
        INY
        CPX #$FF
        BEQ @nd
        TXA
        AND #$10
        BEQ @nd
        LDA #'/'
        STA (ptr2),Y
@nd:    LDA cnt
        CMP fsel
        BNE @next
        JSR invline
@next:  INC mrow
        LDA mrow
        CMP #15
        BNE @row
        RTS

; ============================================================================
; Reading a file: clus = current cluster, BUF = current sector, bpos = next byte in BUF
; ============================================================================
; sopen: file of the table entry (ptr). ptr is kept
sopen:  LDY #16
        LDX #0
@s:     LDA (ptr),Y
        STA fsize,X
        INY
        INX
        CPX #4
        BNE @s
        LDY #12
        LDX #0
@c:     LDA (ptr),Y
        STA clus,X
        INY
        INX
        CPX #4
        BNE @c
        LDA fsize
        STA left
        LDA fsize+1
        STA left+1
        LDA fsize+2
        STA left+2
        LDX #0
        STX sbs
        STX bpos
        LDA #>BUF
        STA bpos+1
        LDA fsize+3
        BNE @err                ; 16 MB and more
        LDA left
        ORA left+1
        ORA left+2
        BEQ @empty
        JSR c2lba
        BCS @x
        JSR setbuf
        JMP rdsec
@empty: LDA #0                  ; no data: no old header in BUF
@z:     STA BUF,X
        INX
        CPX #16
        BNE @z
        CLC
        RTS
@err:   SEC
@x:     RTS

; nextsec: next sector of the file -> BUF. A = 1: write the old contents of BUF to the SRAM too
; (all of it, or nothing if C = 1). C = 1 error or end of the chain
nextsec:PHA
        INC sbs
        LDA sbs
        CMP spc
        BNE @same
        LDA #0
        STA sbs
        JSR nextcl
        BCS @e
        JSR c2lba
        BCS @e
        BCC @rd
@same:  LDX #lba
        JSR inc4
@rd:    JSR setbuf
        PLA
        STA pend
        JSR rdsec
        LDA #0
        STA pend
        STA bpos
        LDA #>BUF
        STA bpos+1
        RTS
@e:     PLA
        SEC
        RTS

; getb: next byte -> A. C = 1 end of the file or error. X is kept
getb:   LDA left
        ORA left+1
        ORA left+2
        BEQ @e
        LDA bpos+1
        CMP #>(BUF+$200)
        BCC @g
        TXA
        PHA
        LDA #0
        JSR nextsec
        PLA
        TAX
        BCS @e
@g:     LDA left
        BNE @l0
        LDA left+1
        BNE @l1
        DEC left+2
@l1:    DEC left+1
@l0:    DEC left
        LDY #0
        LDA (bpos),Y
        INC bpos
        BNE @ok
        INC bpos+1
@ok:    CLC
        RTS
@e:     SEC
        RTS

; copyrest: rest of the file -> SRAM port. Whole sectors go out while the next one comes in
copyrest:
        LDA #1
        STA bar
        LDX #16                 ; a block for 8 KB, 32 KB from 256K on, 64 KB from 1 MB on
        LDA fsize+2
        CMP #4
        BCC @bl
        LDX #64
        CMP #$10
        BCC @bl
        LDX #128
@bl:    STX barl
        STX barn
@sect:  LDA bpos                ; at the start of a sector and more than 512 bytes left?
        BNE @bytes
        LDA bpos+1
        CMP #>BUF
        BNE @bytes
        LDA left+2
        BNE @fast
        LDA left+1
        CMP #2
        BCC @bytes
        BNE @fast
        LDA left
        BEQ @bytes
@fast:  SEC
        LDA left+1
        SBC #2
        STA left+1
        BCS @f1
        DEC left+2
@f1:    LDA #1
        JSR nextsec
        BCS @x
        JSR progress
        JMP @sect
@bytes: LDA left                ; first or last sector: byte by byte
        ORA left+1
        ORA left+2
        BEQ @done
        LDA bpos+1
        CMP #>(BUF+$200)
        BCS @more
        JSR getb
        JSR srw
        JMP @bytes
@more:  LDA #0
        JSR nextsec
        BCS @x
        JSR progress
        JMP @sect
@done:  BIT SRS                 ; last byte written
        BMI @done
        CLC
@x:     RTS

; progress: one more block in row 8 for every barl sectors, columns 1-30
progress:
        DEC barn
        BNE @x
        LDA barl
        STA barn
        LDX bar
        CPX #31
        BCS @x
        LDA #35
        STA SCR+8*32,X
        INC bar
@x:     RTS

; ============================================================================
; ATR -> drive ftype
; ============================================================================
loadatr:JSR sopen
        JCS ld_rderr
        LDY #8                  ; extension XEX?
        LDA (ptr),Y
        CMP #'X'
        JEQ loadxex
        LDX #2                  ; image = the ATR file; does it fit?
@sz:    LDA fsize,X
        STA SPAN,X
        DEX
        BPL @sz
        LDA fsize+3
        JNE ld_big
        JSR dfit
        JCS ld_big
        LDY #0                  ; header in BUF: $96 $02
        LDA BUF
        CMP #$96
        JNE ld_bad
        LDA BUF+1
        CMP #$02
        JNE ld_bad
        LDA BUF+5               ; sector size 128 / 256
        BNE @s256
        LDA BUF+4
        CMP #$80
        JNE ld_bad
        LDA #0
        BEQ @ss
@s256:  CMP #1
        JNE ld_bad
        LDA BUF+4
        JNE ld_bad
        LDA #1
@ss:    STA tmp
        JSR cls
        LDX #<m_load
        LDY #>m_load
        JSR prints
        JSR dprep
        JSR copyrest
        JCS ld_rderr
        ; drive table
        LDA ftype
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA tmp
        STA DRV+1,X
        ; data size = file size - 16
        SEC
        LDA fsize
        SBC #16
        STA t32
        LDA fsize+1
        SBC #0
        STA t32+1
        LDA fsize+2
        SBC #0
        STA t32+2
        LDA tmp
        BNE @n256
        LDA t32                 ; sectors = size >> 7
        ASL A
        LDA t32+1
        ROL A
        STA DRV+2,X
        LDA t32+2
        ROL A
        STA DRV+3,X
        JMP ld_name
@n256:  SEC                     ; sectors = (size - 384) >> 8 + 3
        LDA t32+1
        SBC #1
        STA t32+1
        LDA t32+2
        SBC #0
        STA t32+2
        LDA t32
        SEC
        SBC #$80
        LDA t32+1
        SBC #0
        STA t32+1
        LDA t32+2
        SBC #0
        STA t32+2
        CLC
        LDA t32+1
        ADC #3
        STA DRV+2,X
        LDA t32+2
        ADC #0
        STA DRV+3,X
; name of the file fsel + "loaded" flag into the drive table entry ftype
ld_name:JSR name8
        LDA fsel
        JSR entptr
        LDA ftype
        ASL A
        ASL A
        ASL A
        ASL A
        PHA
        TAX
        LDY #0
@cn:    LDA N8,Y
        STA DRV+4,X
        INX
        INY
        CPY #8
        BNE @cn
        PLA
        TAX
        LDA #1
        STA DRV,X
        CLC
        RTS

; dprep: room for the image of drive ftype (SPAN bytes): everything it overwrites is ejected,
; first the old image of the drive itself. SRAM port at the start of the image. tmp is kept
dprep:  JSR dclr
        JSR dspan
        JSR isbig
        BCC @n
        LDA cart_sh             ; over the cartridge and the tape
        BEQ @t
        LDA #0
        STA cart_sh
        LDA #1
        STA dirty
@t:     JSR teject
        LDA #$20
        STA DRV+13
        BNE @s
@n:     LDA ftype               ; slot of the drive
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA #0
        STA DRV+13,X
        LDA ftype
        ASL A
        ADC ftype
        ADC #$30
@s:     LDX #0
        LDY #0
        JMP setsa

; isbig: C=1 if SPAN is more than the 4 slots (768K, only in D1)
isbig:  LDA #0
        CMP SPAN
        LDA #0
        SBC SPAN+1
        LDA #$0C
        SBC SPAN+2
        LDA #0                  ; C = 0: SPAN > $0C0000
        ROL A
        EOR #1
        LSR A
        RTS

; ejbig: the cartridge or the tape comes in: eject a D1 image that lies there. tmp is kept
ejbig:  LDA DRV+13
        BEQ @x
        LDA #0
        STA DRV
        STA DRV+12
        STA DRV+13
@x:     RTS

; dfit: C=0 if SPAN fits: 2 MB in D1, else the SRAM slots of drives ftype..3 ((4 - ftype) * 192K)
dfit:   LDA #$20
        LDX ftype
        BEQ @l
        LDA #4
        SEC
        SBC ftype
        STA lfx
        ASL A
        ADC lfx                 ; limit in 64K units
@l:     CMP SPAN+2
        BEQ @eq
        BCS @ok
@no:    SEC
        RTS
@eq:    LDA SPAN+1
        ORA SPAN
        BNE @no
@ok:    CLC
        RTS

; dclr: before loading drive ftype: eject every drive k < ftype whose big image reaches
; into the slot of ftype (it would be overwritten)
dclr:   LDX #0
@k:     CPX ftype
        BEQ @x
        TXA
        ASL A
        ASL A
        ASL A
        ASL A
        TAY
        LDA DRV,Y
        AND #$01
        BEQ @n
        TXA
        CLC
        ADC DRV+12,Y
        CMP ftype
        BEQ @n
        BCC @n
        LDA #0
        STA DRV,Y
        STA DRV+12,Y
@n:     INX
        BNE @k
@x:     RTS

; dspan: slots used by the new image of drive ftype -> DRV+12; the drives behind it
; whose slots it uses are ejected
dspan:  LDX ftype               ; drive sound: head of this drive on track 0
        LDA #0
        STA TRK,X
        LDX #2
@cp:    LDA SPAN,X
        STA t32,X
        DEX
        BPL @cp
        LDY #0
@c:     INY                     ; n = ceil(SPAN / $30000)
        SEC
        LDA t32+2
        SBC #3
        STA t32+2
        BCC @d
        ORA t32+1
        ORA t32
        BNE @c
@d:     CPY #5                  ; more than 768K: all 4 slots
        BCC @m
        LDY #4
@m:     LDA ftype
        STA lfx
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        TYA
        STA DRV+12,X
        LDA #0                  ; not loaded until the copy is complete
        STA DRV,X
@e:     DEY
        BEQ @x
        INC lfx
        LDA lfx
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA #0
        STA DRV,X
        STA DRV+12,X
        BEQ @e
@x:     RTS

; ============================================================================
; XEX -> drive ftype as a virtual SD disk: ATR header, boot sectors 1-3 = xexboot
; (Atari side loader, length patched at offset 9), sectors 4.. = the file.
; In D1 the Atari is cold started without BASIC (OPTION held) and boots it.
; ============================================================================
loadxex:CLC                     ; image = 16 + 384 + size, slots ftype..3
        LDA fsize
        ADC #$90
        STA SPAN
        LDA fsize+1
        ADC #$01
        STA SPAN+1
        LDA fsize+2
        ADC #0
        STA SPAN+2
        LDA fsize+3
        ADC #0
        JNE ld_big
        JSR dfit
        JCS ld_big
        JSR cls
        LDX #<m_load
        LDY #>m_load
        JSR prints
        JSR dprep
        LDX #0                  ; ATR header
@h:     LDA atrhdr,X
        JSR srw
        INX
        CPX #16
        BNE @h
        LDX #0                  ; loader, bytes 0-8
@l1:    LDA xexboot,X
        JSR srw
        INX
        CPX #9
        BNE @l1
        LDA fsize               ; length
        JSR srw
        LDA fsize+1
        JSR srw
        LDA fsize+2
        JSR srw
        LDX #12                 ; rest of the loader
@l2:    LDA xexboot,X
        JSR srw
        INX
        BNE @l2
@l3:    LDA xexboot+256,X
        JSR srw
        INX
        CPX #128
        BNE @l3
        JSR copyrest
        JCS ld_rderr
        LDA ftype               ; drive table: SD, sectors = (size + 127) >> 7 + 3
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDA #0
        STA DRV+1,X
        CLC
        LDA fsize
        ADC #$7F
        STA t32
        LDA fsize+1
        ADC #0
        STA t32+1
        LDA fsize+2
        ADC #0
        STA t32+2
        LDA t32
        ASL A
        LDA t32+1
        ROL A
        STA t32
        LDA t32+2
        ROL A
        STA t32+1
        CLC
        LDA t32
        ADC #3
        STA DRV+2,X
        LDA t32+1
        ADC #0
        STA DRV+3,X
        JSR ld_name
        LDA ftype
        BNE @nb
        LDA #60                 ; D1: boot it, BASIC off for this start
        STA optfr
        LDA #$20
        STA bootk
        LDA #1
        STA dirty
        SEC
        RTS
@nb:    CLC
        RTS

; ============================================================================
; Cassette: CAS file -> SRAM $3C0000, played through tape_handler (FSK)
;   FIFO word: bits 31:1 duration in clk_sys cycles (28.359375 MHz), bit 0 level;
;   bits 31:2 = 0: marker (bit 0 active). The firmware writes the next word only
;   when the FIFO is empty and the motor runs, so the tape stops with the motor.
;   Chunks: baud (aux = baud rate), data (aux = gap in ms, then bytes 8N1),
;   fsk (16-bit durations in 0.1 ms, levels 0/1 alternating); others skipped.
; ============================================================================
loadcas:JSR sopen
        JCS ld_rderr
        LDA fsize+2             ; max 256K
        CMP #4
        JCS ld_big
        LDA BUF                 ; "FUJI"
        CMP #'F'
        JNE ld_bad
        LDA BUF+1
        CMP #'U'
        JNE ld_bad
        JSR cls
        LDX #<m_load
        LDY #>m_load
        JSR prints
        JSR ejbig
        LDA #CASBASE
        LDX #0
        LDY #0
        JSR setsa
        JSR copyrest
        JCS ld_rderr
        LDA fsize
        STA tend
        LDA fsize+1
        STA tend+1
        LDA fsize+2
        STA tend+2
        JSR name8
        LDA fsel
        JSR entptr
        LDY #0
@cn:    LDA N8,Y
        STA TNAME,Y
        INY
        CPY #8
        BNE @cn
        JSR trewind
        JSR cls                 ; boot or insert only?
        LDX #<m_casq
        LDY #>m_casq
        JSR prints
        JSR rawinp
        STA inp_prev
@w:     JSR waitfr
        JSR getinp
        CMP #3
        BEQ @boot
        CMP #4
        BNE @w
        CLC                     ; insert only: back to the menu
        RTS
@boot:  LDA #$E0                ; OPTION + START + SPACE: cassette boot without BASIC
        STA bootk
        LDA #120
        STA optfr
        LDA #1
        STA dirty
        SEC
        RTS

; trewind: tape to the start (also insert); teject: remove the cassette
trewind:LDA #0
        STA tptr
        STA tptr+1
        STA tptr+2
        STA tready
        STA tbit+2
        STA tbit+3
        LDA #<47265             ; 600 baud until a baud chunk
        STA tbit
        LDA #>47265
        STA tbit+1
        LDA #5                  ; first word: marker "active"
        STA tst
        LDA #1
        STA tins
        STA TAPEC               ; FIFO reset pulse
        LDA #0
        STA TAPEC
        RTS

teject: LDA #0
        STA tins
        LDA #1
        STA TAPEC
        LDA #0
        STA TAPEC
        RTS

; tape_poll (main loop): next word into the FIFO when it is empty and the motor runs
tape_poll:
        LDA tins
        BEQ @x
        LDA TAPEC
        AND #$05
        CMP #$05
        BNE @x
        LDA tready
        BNE @push
        JSR tnext
        BCS @x
@push:  LDA tw
        STA TAPEW
        LDA tw+1
        STA TAPEW+1
        LDA tw+2
        STA TAPEW+2
        LDA tw+3
        STA TAPEW+3             ; pushes the word
        LDA #0
        STA tready
        JSR tnext               ; prepare the following one
        BCS @x
        LDA #1
        STA tready
@x:     RTS

; trd: next byte of the CAS file -> A, C=1 at the end
trd:    LDA tptr
        CMP tend
        LDA tptr+1
        SBC tend+1
        LDA tptr+2
        SBC tend+2
        BCS @e
        LDA tptr+2
        CLC
        ADC #CASBASE
        LDX tptr+1
        LDY tptr
        JSR setsa
        JSR srr
        INC tptr
        BNE @ok
        INC tptr+1
        BNE @ok
        INC tptr+2
@ok:    CLC
@e:     RTS

; tnext: next word -> tw, C=1 none (end of the tape)
tnext:  LDA tst
        CMP #4
        BNE @go
        SEC
        RTS
@go:    CMP #5
        BNE @s0
        LDA #0                  ; start: marker active
        STA tst
        LDA #1
        STA tw
        LDA #0
        STA tw+1
        STA tw+2
        STA tw+3
        CLC
        RTS
@s0:    CMP #0
        JNE @s1
        JSR trd                 ; chunk header: type (trd changes X/Y), length, aux
        JCS @end
        STA ttype
        JSR trd
        JCS @end
        STA ttype+1
        JSR trd
        JCS @end
        STA ttype+2
        JSR trd
        JCS @end
        STA ttype+3
        JSR trd
        BCS @end
        STA tlen
        JSR trd
        BCS @end
        STA tlen+1
        JSR trd
        BCS @end
        STA taux
        JSR trd
        BCS @end
        STA taux+1
        LDA ttype
        CMP #'b'
        BNE @nb
        JSR setbaud
        JMP @skip
@nb:    CMP #'d'
        BNE @nd
        LDA #1                  ; data: gap first
        STA tst
        JMP tnext
@nd:    CMP #'f'
        BNE @skip
        LDA ttype+1
        CMP #'s'
        BNE @skip
        LDA #0
        STA tflv
        LDA #3
        STA tst
        JMP tnext
@skip:  JSR tskip
        JMP tnext
@end:   LDA #4                  ; end of the file: marker inactive
        STA tst
        LDA #0
        STA tw
        STA tw+1
        STA tw+2
        STA tw+3
        CLC
        RTS
@s1:    CMP #1
        BNE @s2
        LDA taux                ; gap in pieces of up to 50 ms, level 1
        ORA taux+1
        BNE @gp
        LDA #$FF
        STA tbn
        LDA #2
        STA tst
        JMP tnext
@gp:    LDA taux+1
        BNE @g50
        LDA taux
        CMP #50
        BCC @gl
@g50:   LDA #50
@gl:    STA mA
        LDA #0
        STA mA+1
        SEC
        LDA taux
        SBC mA
        STA taux
        LDA taux+1
        SBC #0
        STA taux+1
        LDA #<28359             ; 1 ms
        STA mB
        LDA #>28359
        STA mB+1
        JSR mul16
        LDA #1
        STA tl
        JMP temit
@s2:    CMP #2
        BNE @s3
        LDA tbn                 ; data bytes, 8N1, LSB first
        BPL @bit
        LDA tlen
        ORA tlen+1
        BNE @nbt
        STA tst                 ; chunk done -> header
        JMP tnext
@nbt:   JSR trd
        BCS @end
        STA tbyte
        LDA tlen
        BNE @dl
        DEC tlen+1
@dl:    DEC tlen
        LDA #0
        STA tbn
@bit:   LDX tbn
        LDA #0                  ; start bit
        CPX #0
        BEQ @lv
        LDA #1                  ; stop bit
        CPX #9
        BEQ @lv
        LSR tbyte
        LDA #0
        ROL A
@lv:    STA tl
        INX
        CPX #10
        BNE @bn
        LDX #$FF
@bn:    STX tbn
        LDX #3
@bc:    LDA tbit,X
        STA tcnt,X
        DEX
        BPL @bc
        JMP temit
@s3:    LDA tlen+1              ; fsk: durations in 0.1 ms
        BNE @f2
        LDA tlen
        CMP #2
        BCS @f2
        JSR tskip               ; odd rest
        LDA #0
        STA tst
        JMP tnext
@f2:    JSR trd
        JCS @end
        STA mA
        JSR trd
        JCS @end
        STA mA+1
        SEC
        LDA tlen
        SBC #2
        STA tlen
        LDA tlen+1
        SBC #0
        STA tlen+1
        LDA #<2836
        STA mB
        LDA #>2836
        STA mB+1
        JSR mul16
        LDA tflv
        STA tl
        EOR #1
        STA tflv
        ; fall through
; temit: tw = (tcnt >> tspd) << 1 | tl, duration at least 2
temit:  LDX tspd
        BEQ @sh
@sr:    LSR tcnt+3
        ROR tcnt+2
        ROR tcnt+1
        ROR tcnt
        DEX
        BNE @sr
@sh:    LDA tcnt+3
        ORA tcnt+2
        ORA tcnt+1
        BNE @big
        LDA tcnt
        CMP #2
        BCS @big
        LDA #2
        STA tcnt
@big:   LDA tl
        LSR A                   ; C = level
        ROL tcnt
        ROL tcnt+1
        ROL tcnt+2
        ROL tcnt+3
        LDX #3
@cp:    LDA tcnt,X
        STA tw,X
        DEX
        BPL @cp
        CLC
        RTS

; tskip: skip the rest of the chunk (tlen bytes)
tskip:  CLC
        LDA tptr
        ADC tlen
        STA tptr
        LDA tptr+1
        ADC tlen+1
        STA tptr+1
        BCC @x
        INC tptr+2
@x:     LDA #0
        STA tlen
        STA tlen+1
        RTS

; setbaud: tbit = 28359375 / taux (taux = 0: unchanged)
setbaud:LDA taux
        ORA taux+1
        BEQ @x
        LDA taux
        STA mA
        LDA taux+1
        STA mA+1
        LDA #$CF                ; 28359375 = $01B0BACF
        STA tbit
        LDA #$BA
        STA tbit+1
        LDA #$B0
        STA tbit+2
        LDA #$01
        STA tbit+3
        LDA #0
        STA mR
        STA mR+1
        LDX #32
@l:     ASL tbit
        ROL tbit+1
        ROL tbit+2
        ROL tbit+3
        ROL mR
        ROL mR+1
        BCS @sub
        LDA mR
        CMP mA
        LDA mR+1
        SBC mA+1
        BCC @nx
@sub:   LDA mR
        SEC
        SBC mA
        STA mR
        LDA mR+1
        SBC mA+1
        STA mR+1
        INC tbit
@nx:    DEX
        BNE @l
@x:     RTS

; mul16: tcnt = mA * mB (16 x 16 -> 32)
mul16:  LDA #0
        STA tcnt+2
        STA tcnt+3
        LDX #16
@l:     LSR mA+1
        ROR mA
        BCC @n
        CLC
        LDA tcnt+2
        ADC mB
        STA tcnt+2
        LDA tcnt+3
        ADC mB+1
        STA tcnt+3
@n:     ROR tcnt+3
        ROR tcnt+2
        ROR tcnt+1
        ROR tcnt
        DEX
        BNE @l
        RTS

atrhdr: .byte $96, $02, 0, 0, $80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0

ld_rderr:                       ; READ ERROR  R1 TK LBA(8 hex) card
        LDA #14
        STA row
        JSR rowptr
        LDY #31
        LDA #$20
@sp:    STA (ptr2),Y
        DEY
        BPL @sp
        LDY #12
        LDA rdr1
        JSR hexbyte
        INY
        LDA rdtk
        JSR hexbyte
        INY
        LDX #3
@l:     LDA lba,X
        STX tmp
        JSR hexbyte
        LDX tmp
        DEX
        BPL @l
        INY
        LDA sdsel
        LSR A
        LSR A
        CLC
        ADC #$31                ; screen code '1' / '2'
        STA (ptr2),Y
        LDA #12                 ; row 12: OK + LBA of the last good read
        STA row
        JSR rowptr
        LDY #31
        LDA #$20
@s1:    STA (ptr2),Y
        DEY
        BPL @s1
        LDY #12
        LDA #$0F                ; screen code 'O'
        STA (ptr2),Y
        INY
        LDA #$0B                ; 'K'
        STA (ptr2),Y
        LDY #18
        LDX #3
@lo:    LDA lastok,X
        STX tmp
        JSR hexbyte
        LDX tmp
        DEX
        BPL @lo
        LDA #13                 ; row 13: R1 / init result / last init R1 of each retry
        STA row
        JSR rowptr
        LDY #31
        LDA #$20
@s2:    STA (ptr2),Y
        DEY
        BPL @s2
        LDY #1
        LDX #0
@dg:    CPX DGI
        BCS @dx
        CPY #30
        BCS @dx
        LDA DGB,X
        STX tmp
        JSR hexbyte
        INY
        LDX tmp
        INX
        BNE @dg
@dx:    LDA #15                 ; row 15: C8 + CMD8 R1 of each re-initialisation
        STA row
        JSR rowptr
        LDY #31
        LDA #$20
@s3:    STA (ptr2),Y
        DEY
        BPL @s3
        LDY #1
        LDA #$03                ; screen code 'C'
        STA (ptr2),Y
        INY
        LDA #$38                ; '8'
        STA (ptr2),Y
        INY
        INY
        LDX #0
@d8:    CPX D8I
        BCS @d8x
        LDA D8B,X
        STX tmp
        JSR hexbyte
        INY
        LDX tmp
        INX
        BNE @d8
@d8x:
        LDX #<m_rderr
        LDY #>m_rderr
        JSR msg
        CLC
        RTS
ld_bad: LDX #<m_bad
        LDY #>m_bad
        JSR msg
        CLC
        RTS
ld_big: LDX #<m_big
        LDY #>m_big
        JSR msg
        CLC
        RTS

; ============================================================================
; Cartridge: CAR (16 byte header, type) or raw ROM/BIN (type by size) -> $200000
; ============================================================================
loadcart:
        JSR sopen
        JCS ld_rderr
        LDA fsize+2             ; up to 1 MB (+ header)
        CMP #$11
        BCS ld_big
        LDY #8                  ; extension CAR?
        LDA (ptr),Y
        CMP #'C'
        BNE @raw
        LDA BUF                 ; "CART"
        CMP #'C'
        JNE @bad
        LDA BUF+1
        CMP #'A'
        JNE @bad
        LDA BUF+4               ; type (big endian), only types < 256
        ORA BUF+5
        ORA BUF+6
        BNE @uns
        LDX #0
@ty:    LDA cartab,X
        BEQ @uns
        CMP BUF+7
        BEQ @tf
        INX
        INX
        BNE @ty
@tf:    LDA cartab+1,X
        STA tmp
        LDX #16                 ; skip the header
@sk:    JSR getb
        DEX
        BNE @sk
        JMP @load
@raw:   LDA fsize+2             ; raw: 2K, 4K, 8K, 16K
        BNE @uns
        LDA fsize
        BNE @uns
        LDX #0
@rs:    LDA rawsz,X
        BEQ @uns
        CMP fsize+1
        BEQ @rf
        INX
        INX
        BNE @rs
@rf:    LDA rawsz+1,X
        STA tmp
@load:  JSR cls
        LDX #<m_load
        LDY #>m_load
        JSR prints
        JSR ejbig
        LDA #$20
        LDX #0
        LDY #0
        JSR setsa
        JSR copyrest
        JCS ld_rderr
        LDA tmp
        STA cart_sh
        JSR name8
        LDA fsel
        JSR entptr
        LDY #0
@cn:    LDA N8,Y
        STA CNAME,Y
        INY
        CPY #8
        BNE @cn
        LDA #1
        STA dirty
        SEC                     ; close the menu, cold start
        RTS
@bad:   JMP ld_bad
@uns:   LDX #<m_uns
        LDY #>m_uns
        JSR msg
        CLC
        RTS

; ============================================================================
; OS / BASIC ROM files (slot rslot): 0 OS XL/XE 16K -> $114000, 1 OS 400/800 10K -> $119800
; (core OS address $708000 + $1800), 2 BASIC 8K -> $110000
; ============================================================================
; romname: ptr2 = name of slot rslot (ROMN + 16 * rslot)
romname:LDA rslot
        ASL A
        ASL A
        ASL A
        ASL A
        CLC
        ADC #<ROMN
        STA ptr2
        LDA #>ROMN
        STA ptr2+1
        RTS

; romp: pathp = directory of the ROM file of slot rslot
romp:   LDA rslot
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        STA pathp
        LDA #>ROMP
        STA pathp+1
        RTS

; romlset: long name (lp, 0-terminated) -> ROML of slot rslot (max. 31 characters)
romlset:LDA rslot
        ASL A
        ASL A
        ASL A
        ASL A
        ASL A
        TAX
        LDY #0
@c:     LDA (lp),Y
        STA ROML,X
        BEQ @x
        INX
        INY
        CPY #31
        BNE @c
        LDA #0
        STA ROML,X
@x:     RTS

; romload: file (entry ptr) -> slot rslot. C=0 ok; C=1: A = 1 wrong size (nothing changed),
; 2 read error (slot partly overwritten)
romload:JSR sopen
        BCS @rd
        LDX rslot
        LDA fsize
        ORA fsize+2
        ORA fsize+3
        BNE @sz
        LDA fsize+1
        CMP rs_sz,X
        BNE @sz
        JSR romname
        LDY #10
@n:     LDA (ptr),Y
        STA (ptr2),Y
        DEY
        BPL @n
        LDX rslot
        LDY #0
        LDA rs_mid,X
        TAX
        LDA #$11
        JSR setsa
        JSR copyrest
        BCS @rd
        CLC
        RTS
@sz:    LDA #1
        SEC
        RTS
@rd:    LDA #2
        SEC
        RTS

; rombuilt: slot rslot back to the built-in ROM
rombuilt:
        JSR romslot
        JSR romname
        LDA #0
        TAY
        STA (ptr2),Y
romclr: JSR romp                ; no directory, no long name
        LDA #0
        TAY
        STA (pathp),Y
        LDA #<romz
        STA lp
        LDA #>romz
        STA lp+1
        JMP romlset
romz:   .byte 0

; file list: <BUILT-IN> picked
rombi:  JSR rombuilt
romchg: LDA #1
        STA dirty
        STA cfgchg
        CLC
        RTS

; file list: ROM file picked
loadrom:JSR cls
        LDX #<m_load
        LDY #>m_load
        JSR prints
        LDA fsel
        JSR entptr
        JSR romload
        BCS @er
        LDY #0                  ; directory of the list -> ROMP
        LDA (pathp),Y
        PHA
        LDA pathp
        STA ptr
        LDA pathp+1
        STA ptr+1
        JSR romp
        PLA
        BEQ @np                 ; unknown (too deep): search /ATARI/ROMS, /ATARI
        LDY #0
@cp:    LDA (ptr),Y
        STA (pathp),Y
        BEQ @nm
        INY
        CPY #63
        BNE @cp
        LDA #0
        STA (pathp),Y
        BEQ @nm
@np:    LDA #0
        TAY
        STA (pathp),Y
@nm:    LDA sdsel               ; card of the file
        LSR A
        LSR A
        LDX rslot
        STA ROMC,X
        LDA fsel                ; display name -> ROML
        JSR lfnptr
        JSR romlset
        JMP romchg
@er:    CMP #1
        BEQ @sz
        JSR rombuilt            ; read error: built-in ROM again
        JSR romchg
        JMP ld_rderr
@sz:    LDX #<m_rsz
        LDY #>m_rsz
        JSR msg
        CLC
        RTS

; romdir: clus = /ATARI/ROMS if it is in the directory clus
romdir: LDX #3
@s:     LDA clus,X
        STA dsave,X
        DEX
        BPL @s
        LDA #<n_roms
        STA p3
        LDA #>n_roms
        STA p3+1
        LDA #1
        JSR findin
        BCC @x
        LDX #3
@r:     LDA dsave,X
        STA clus,X
        DEX
        BPL @r
@x:     RTS

; ============================================================================
; SETUP.CFG in /ATARI: text lines KEY=VALUE, the first 512 bytes are used. Read at
; power-up, written back (one sector, CMD24) when a setting changes; created if missing.
; ============================================================================
cfginit:JSR mount
        BCC @m
        RTS
@m:     LDA sdsel               ; SETUP.CFG and ROM files stay on this card
        STA syssel
     JSR finddir             ; /ATARI (or the root)
        LDX #3
@a:     LDA clus,X
        STA atdir,X
        DEX
        BPL @a
        JSR romdir              ; ROM files: /ATARI/ROMS (or /ATARI)
        LDX #3
@r:     LDA clus,X
        STA rdir,X
        DEX
        BPL @r
        JSR atclus
        LDA #<n_ent
        STA p3
        LDA #>n_ent
        STA p3+1
        LDA #3
        JSR findin
        BCC @fnd
        LDA wrlock              ; read error, not "missing": never create it then
        JNE @rom
        LDA #1
        STA cfgmiss
        JNE @rom
@fnd:   LDA FENT+16             ; empty file: nothing to read, not written
        ORA FENT+17
        ORA FENT+18
        ORA FENT+19
        BEQ @rom
        LDX #3
@c:     LDA FENT+12,X
        STA cfgcl,X
        STA clus,X
        DEX
        BPL @c
        JSR c2lba
        JSR cfgdst
        JSR rdsec
        BCS @rom
        LDX #15                 ; start of the file: checked before every write
@sg:    LDA CFGBUF,X
        STA CFGSIG,X
        DEX
        BPL @sg
        LDA FENT+18             ; >= 512 bytes: settings are written back
        ORA FENT+19
        BNE @long
        LDA FENT+17
        CMP #2
        BCC @short
@long:        LDA #1
        STA cfgok
        BNE @p
@short: LDA #1                  ; shorter (edited on a PC): written as 512 bytes, size set then
        STA cfgok
        STA cfgfix
        LDX #3
@fd:    LDA FDLBA,X
        STA CFDLBA,X
        DEX
        BPL @fd
        LDA FDPTR
        STA CFDOFF
        LDA FDPTR+1
        STA CFDOFF+1
        LDA FENT+16             ; text ends at the file size
        STA ptr
        LDA FENT+17
        CLC
        ADC #>CFGBUF
        STA ptr+1
        LDY #0
        TYA
        STA (ptr),Y
@p:     JSR cfgparse
@rom:   JSR romauto
        JSR catinit
        LDA cfgmiss
        BEQ @x
        JSR sysmnt
        BCS @x
        JSR cfgcreate
@x:     RTS

atclus: LDX #3
@c:     LDA atdir,X
        STA clus,X
        DEX
        BPL @c
        RTS

cfgdst: LDA #<CFGBUF
        STA dst
        LDA #>CFGBUF
        STA dst+1
        RTS

; romauto: load the ROM files named in SETUP.CFG (/ATARI/ROMS, then /ATARI); missing or
; unusable file -> built-in ROM
romauto:LDA #0
        STA rslot
@l:     JSR romname
        LDY #0
        LDA (ptr2),Y
        JEQ @nx
        LDX rslot               ; card of the file mounted?
        LDA ROMC,X
        ASL A
        ASL A
        CMP sdsel
        BEQ @mt
        STA want
        JSR mount
        BCS @bi
        LDX rslot
        LDA ROMC,X
        ASL A
        ASL A
        CMP sdsel
        BNE @bi                 ; only the other card answered
@mt:    JSR romp                ; directory from SETUP.CFG?
        LDY #0
        LDA (pathp),Y
        BEQ @old
        JSR resolve
        BCS @bi
        JSR romname
        LDA ptr2
        STA p3
        LDA ptr2+1
        STA p3+1
        LDA #3
        JSR findin
        BCC @ld
        BCS @bi
@old:   LDA sdsel               ; no directory: /ATARI/ROMS, /ATARI of the SETUP.CFG card
        CMP syssel
        BNE @bi
        LDA ptr2
        STA p3
        LDA ptr2+1
        STA p3+1
        LDX #3
@d:     LDA rdir,X
        STA clus,X
        DEX
        BPL @d
        LDA #3
        JSR findin
        BCC @ld
        JSR atclus
        LDA #3
        JSR findin
        BCS @bi
@ld:    LDA #<FENT
        STA ptr
        LDA #>FENT
        STA ptr+1
        JSR romload
        BCS @bi
        LDA #<FLFN
        STA lp
        LDA #>FLFN
        STA lp+1
        JSR romlset
        JMP @nx
@bi:    JSR rombuilt
@nx:    INC rslot
        LDA rslot
        CMP #3
        JNE @l
        LDA cfg0_sh             ; 400/800: memory 8K..52K
        AND #$0F
        CMP #$0D
        BCC @x
        LDA cfg0_sh
        AND #$F8
        ORA #$03
        STA cfg0_sh
@x:     RTS

; cfgparse: lines KEY=VALUE in CFGBUF -> KEYB, VALB, cfgkey
cfgparse:
        LDA #<CFGBUF
        STA cpp
        LDA #>CFGBUF
        STA cpp+1
@line:  JSR cfgget
        BCS @x
        JSR upc
        CMP #'A'
        BCC @skip
        CMP #'Z'+1
        BCS @skip
        LDX #0
@key:   CMP #'='
        BEQ @val
        CMP #$0D
        BEQ @line
        CMP #$0A
        BEQ @line
        CMP #$21                ; spaces do not count
        BCC @kn
        CPX #15
        BCS @kn
        JSR upc
        STA KEYB,X
        INX
@kn:    JSR cfgget
        BCC @key
@x:     RTS                     ; no "="

@val:   LDA #0
        STA KEYB,X
        TAX
@lead:  JSR cfgget
        BCS @last
        CMP #' '
        BEQ @lead
@ch:    CMP #$21
        BCC @end
        CMP #$3B                ; ";"
        BEQ @end
        CPX #100
        BCS @cn
        JSR upc
        STA VALB,X
        INX
@cn:    JSR cfgget
        BCC @ch
@last:  LDA #0
        STA VALB,X
        JMP cfgkey
@end:   PHA
        LDA #0
        STA VALB,X
        JSR cfgkey
        PLA
@skip:  CMP #$0D                ; to the end of the line
        BEQ @line
        CMP #$0A
        BEQ @line
        JSR cfgget
        BCC @skip
        RTS

; cfgget: next character of CFGBUF -> A; C = 1 at the end (512 bytes, 0 or $1A). X is kept
cfgget: LDA cpp+1
        CMP #>(CFGBUF+$200)
        BCS @x
        LDY #0
        LDA (cpp),Y
        BEQ @e
        CMP #$1A
        BEQ @e
        INC cpp
        BNE @ok
        INC cpp+1
@ok:    CLC
        RTS
@e:     SEC
@x:     RTS

; cfgkey: apply KEYB = VALB
cfgkey: LDA #<keytab
        STA ptr
        LDA #>keytab
        STA ptr+1
        LDX #0
@t:     LDY #0
        LDA (ptr),Y
        CMP #$FF
        BEQ @x
@c:     LDA (ptr),Y
        CMP KEYB,Y
        BNE @s
        CMP #0
        BEQ @hit
        INY
        BNE @c
@s:     LDA (ptr),Y             ; next key
        BEQ @nx
        INY
        BNE @s
@nx:    INY
        TYA
        CLC
        ADC ptr
        STA ptr
        BCC @n2
        INC ptr+1
@n2:    INX
        BNE @t
@hit:   TXA
        ASL A
        TAX
        LDA keyset,X
        STA jvec
        LDA keyset+1,X
        STA jvec+1
        JMP (jvec)
@x:     RTS

; keys (also the order of the written file)
keytab: .asc "MACHINE"
        .byte 0
        .asc "RAM"
        .byte 0
        .asc "OS"
        .byte 0
        .asc "OS800"
        .byte 0
        .asc "BASICROM"
        .byte 0
        .asc "BASIC"
        .byte 0
        .asc "VBXE"
        .byte 0
        .asc "POKEY"
        .byte 0
        .asc "SPEED"
        .byte 0
        .asc "SCANLINES"
        .byte 0
        .asc "VIDEO"
        .byte 0
        .asc "JOYSWAP"
        .byte 0
        .asc "TAPESPEED"
        .byte 0
        .asc "PADMODE"
        .byte 0
        .asc "DISABLEUP"
        .byte 0
        .asc "SDCARD"
        .byte 0
        .asc "DISKSOUND"
        .byte 0
        .asc "DISKSPEED"
        .byte 0
        .asc "DIRDISK"
        .byte 0
        .asc "DIRCART"
        .byte 0
        .asc "DIRCAS"
        .byte 0
        .asc "DIRROM"
        .byte 0
        .asc "DIRDISK2"
        .byte 0
        .asc "DIRCART2"
        .byte 0
        .asc "DIRCAS2"
        .byte 0
        .asc "DIRROM2"
        .byte 0, $FF
keyset: .word k_mach, k_ram, k_os, k_os8, k_basr, k_basic, k_vbxe, k_pokey, k_speed, k_scan, k_vout
        .word k_joy, k_tape, k_pad, k_noup, k_sdc, k_dsnd, k_dspd, k_d0, k_d1, k_d2, k_d3, k_d4, k_d5, k_d6, k_d7
keyput: .word w_mach, w_ram, w_os, w_os8, w_basr, w_basic, w_vbxe, w_pokey, w_speed, w_scan, w_vout
        .word w_joy, w_tape, w_pad, w_noup, w_sdc, w_dsnd, w_dspd, w_d0, w_d1, w_d2, w_d3, w_d4, w_d5, w_d6, w_d7

k_mach: LDA cfg0_sh
        AND #$F7
        LDX VALB
        CPX #'8'
        BNE @s
        ORA #$08
@s:     STA cfg0_sh
        RTS
k_ram:  LDA VALB
        SEC
        SBC #'0'
        CMP #7
        BCS @x
        STA tmp
        LDA cfg0_sh
        AND #$F8
        ORA tmp
        STA cfg0_sh
@x:     RTS
k_os:   LDA #0
        BEQ k_rom
k_os8:  LDA #1
        BNE k_rom
k_basr: LDA #2
k_rom:  STA rslot
        JSR romclr
        LDA syssel              ; no "1:" / "2:": file on the SETUP.CFG card
        LSR A
        LSR A
        LDX VALB+1
        CPX #':'
        BNE @nc
        LDX VALB
        CPX #'1'
        BEQ @c1
        CPX #'2'
        BNE @nc
        LDA #1
        BNE @cs
@c1:    LDA #0
@cs:    PHA
        LDX #0                  ; remove the prefix
@sh:    LDA VALB+2,X
        STA VALB,X
        BEQ @sd
        INX
        BNE @sh
@sd:    PLA
@nc:    LDX rslot
        STA ROMC,X
        LDX #0                  ; directory: up to the last '/'
        LDY #$FF
@sl:    LDA VALB,X
        BEQ @se
        CMP #'/'
        BNE @s1
        TXA
        TAY
@s1:    INX
        BNE @sl
@se:    INY                     ; Y = start of the name
        STY lfx
        BEQ @nd
        DEY
        BNE @cd
        INY                     ; "/NAME": root
@cd:    STY lfi                 ; directory length
        LDY #0
@cc:    LDA VALB,Y
        STA (pathp),Y
        INY
        CPY lfi
        BEQ @ce
        CPY #63
        BNE @cc
@ce:    LDA #0
        STA (pathp),Y
@nd:    JSR romname
        LDY #10                 ; 8.3 name, spaces
        LDA #' '
@f:     STA (ptr2),Y
        DEY
        BPL @f
        LDX lfx
        LDY #0
@n:     LDA VALB,X
        BEQ @x
        CMP #'.'
        BEQ @dot
        CPY #8
        BCS @bad
        STA (ptr2),Y
        INY
        INX
        BNE @n
@dot:   LDY #8
        INX
@e:     LDA VALB,X
        BEQ @x
        CPY #11
        BCS @bad
        STA (ptr2),Y
        INY
        INX
        BNE @e
@x:     LDX #7                  ; "BUILTIN" or an empty name: built-in ROM
@b:     LDA VALB,X
        CMP s_bi,X
        BNE @y
        DEX
        BPL @b
        BMI @bad
@y:     LDA VALB
        BNE @r
@bad:   LDA #0
        TAY
        STA (ptr2),Y
@r:     RTS
k_basic:LDA cfg1_sh
        ORA #$20
        JSR valon
        BCC @s
        AND #$DF
@s:     STA cfg1_sh
        RTS
k_vbxe: LDA VALB
        SEC
        SBC #'0'
        CMP #3
        BCS @x
        STA tmp
        LDA cfg1_sh
        AND #$FC
        ORA tmp
        STA cfg1_sh
@x:     RTS
k_pokey:LDA cfg1_sh
        AND #$EF
        LDX VALB
        CPX #'S'
        BNE @s
        ORA #$10
@s:     STA cfg1_sh
        RTS
k_speed:LDA VALB                ; 1, 2, 4, 8, 16
        LDX VALB+1
        BEQ @d
        CMP #'1'
        BNE @x
        CPX #'6'
        BNE @x
        LDA #16
        BNE @s
@d:     LDX #3
@c:     CMP spdtxt,X
        BEQ @f
        DEX
        BPL @c
@x:     RTS
@f:     SEC
        SBC #'0'
@s:     STA spd_sh
        RTS
k_scan: LDA #$10
        BNE k_ctl
k_joy:  LDA #$04
k_ctl:  STA tmp
        EOR #$FF
        AND ctrl_sh
        JSR valon
        BCC @s
        ORA tmp
@s:     STA ctrl_sh
        RTS
k_tape: LDA VALB
        LDX #2
@c:     CMP tapetxt,X
        BEQ @f
        DEX
        BPL @c
        RTS
@f:     STX tspd
        RTS
; list directories: path -> CATPATH[n]
k_d0:   LDA #>CATPATH
        BNE k_dir
k_d1:   LDA #>CATPATH
        LDX #$40
        BNE k_dirx
k_d2:   LDA #>CATPATH
        LDX #$80
        BNE k_dirx
k_d3:   LDA #>CATPATH
        LDX #$C0
        BNE k_dirx
k_d4:   LDA #>CATP2             ; card 2
        BNE k_dir
k_d5:   LDA #>CATP2
        LDX #$40
        BNE k_dirx
k_d6:   LDA #>CATP2
        LDX #$80
        BNE k_dirx
k_d7:   LDA #>CATP2
        LDX #$C0
        BNE k_dirx
k_dir:  LDX #0
k_dirx: STA pathp+1
        STX pathp
        LDY #0
@c:     LDA VALB,Y
        STA (pathp),Y
        BEQ @x
        INY
        CPY #63
        BNE @c
        LDA #0
        STA (pathp),Y
@x:     RTS

k_sdc:  LDA VALB                ; SDCARD=1 / 2
        CMP #'2'
        BEQ @2
        LDA #0
        BEQ @s
@2:     LDA #1
@s:     STA sdcard
        RTS

k_pad:  LDA VALB                ; STD / UP / FIRE3 / CUP
        LDX #3
@c:     CMP padch,X
        BEQ @f
        DEX
        BPL @c
        RTS
@f:     TXA
        ASL A
        ASL A
        STA tmp
        LDA cfg2_sh
        AND #$F3
        ORA tmp
        STA cfg2_sh
        RTS
padch:  .asc "SUFC"
; DISABLEUP=ON / OFF (CFG2 bit 5)
k_noup: JSR valon
        LDA cfg2_sh
        AND #$DF
        BCC @s
        ORA #$20
@s:     STA cfg2_sh
        RTS
; DISKSOUND=OFF / LOW / HIGH (CFG2 bits 7:6)
k_dsnd: LDA cfg2_sh
        AND #$3F
        LDX VALB
        CPX #'L'
        BNE @h
        ORA #$40
@h:     CPX #'H'
        BNE @s
        ORA #$80
@s:     STA cfg2_sh
        RTS
; DISKSPEED=1X / 2X / 3X
k_dspd: LDA VALB
        SEC
        SBC #'1'
        CMP #3
        BCS @x
        STA dspd
@x:     RTS
; VIDEO=VGA / RGB (CFG2 bit 4)
k_vout: LDA cfg2_sh
        AND #$EF
        LDX VALB
        CPX #'R'
        BNE @s
        ORA #$10
@s:     STA cfg2_sh
        RTS
; valon: value "ON"? C=1 (A kept)
valon:  LDX VALB
        CPX #'O'
        BNE @n
        LDX VALB+1
        CPX #'N'
        BNE @n
        SEC
        RTS
@n:     CLC
        RTS
spdtxt: .asc "1248"
tapetxt:.asc "124"
s_bi:   .asc "BUILTIN"
        .byte 0

; ---- writer: CFGBUF = text of all settings ---------------------------------------------
cfgbuild:
        LDA #<CFGBUF            ; 512 spaces, CR LF at the end
        STA p3
        LDA #>CFGBUF
        STA p3+1
        LDY #0
        LDA #' '
@f:     STA CFGBUF,Y
        STA CFGBUF+$100,Y
        INY
        BNE @f
        LDA #$0D
        STA CFGBUF+$1FE
        LDA #$0A
        STA CFGBUF+$1FF
        LDX #<c_head
        LDY #>c_head
        JSR cstr
        LDA #<keytab
        STA ptr
        LDA #>keytab
        STA ptr+1
        LDA #0
        STA kidx
@k:     LDY #0
        LDA (ptr),Y
        CMP #$FF
        BEQ @x
@c:     LDA (ptr),Y
        BEQ @eq
        JSR cput
        INY
        BNE @c
@eq:    INY                     ; ptr -> next key
        TYA
        CLC
        ADC ptr
        STA ptr
        BCC @n
        INC ptr+1
@n:     LDA #'='
        JSR cput
        LDA ptr                 ; the value writers may use ptr
        PHA
        LDA ptr+1
        PHA
        LDA kidx
        ASL A
        TAX
        LDA keyput,X
        STA jvec
        LDA keyput+1,X
        STA jvec+1
        JSR jind
        PLA
        STA ptr+1
        PLA
        STA ptr
        JSR crlf
        INC kidx
        JMP @k
@x:     RTS
jind:   JMP (jvec)

crlf:   LDA #$0D
        JSR cput
        LDA #$0A
; cput: A -> (p3)+, Y kept
cput:   STY cy
        LDY p3+1                ; SETUP.CFG: stop before the CR LF at the end of the sector
        CPY #>(CFGBUF+$100)
        BNE @w
        LDY p3
        CPY #$FC
        BCS @f
@w:     LDY #0
        STA (p3),Y
        LDY cy
        INC p3
        BNE @r
        INC p3+1
@r:     RTS
@f:     LDY cy
        RTS
; cstr: text X/Y (0-terminated) + CR LF
cstr:   STX ptr
        STY ptr+1
        LDY #0
@c:     LDA (ptr),Y
        BEQ crlf
        JSR cput
        INY
        BNE @c
        RTS
; ctxt: text A/X (0-terminated), no line end
ctxt:   STA ptr
        STX ptr+1
        LDY #0
@c:     LDA (ptr),Y
        BEQ @x
        JSR cput
        INY
        BNE @c
@x:     RTS

w_mach: LDA cfg0_sh
        AND #$08
        BNE @8
        LDA #<c_xl
        LDX #>c_xl
        JMP ctxt
@8:     LDA #<c_800
        LDX #>c_800
        JMP ctxt
w_ram:  LDA cfg0_sh
        AND #$07
w_dig:  ORA #'0'
        JMP cput
w_os:   LDA #0
        BEQ w_rom
w_os8:  LDA #1
        BNE w_rom
w_basr: LDA #2
w_rom:  STA rslot
        JSR romname
        LDY #0
        LDA (ptr2),Y
        BNE @p
        LDA #<s_bi
        LDX #>s_bi
        JMP ctxt
@p:     LDX rslot               ; card: "1:" / "2:"
        LDA ROMC,X
        CLC
        ADC #'1'
        JSR cput
        LDA #':'
        JSR cput
        JSR romp                ; directory, '/'
        LDY #0
        LDA (pathp),Y
        BEQ @nn
        LDA pathp
        LDX pathp+1
        JSR ctxt
        LDY #1
        LDA (pathp),Y
        BEQ @nn                 ; "/" (root): no second '/'
        LDA #'/'
        JSR cput
@nn:    JSR romname
        LDY #0
@n:     LDA (ptr2),Y            ; name without padding, '.', extension
        CMP #' '
        BEQ @d
        JSR cput
        INY
        CPY #8
        BNE @n
@d:     LDY #8
        LDA (ptr2),Y
        CMP #' '
        BEQ @x
        LDA #'.'
        JSR cput
@e:     LDA (ptr2),Y
        CMP #' '
        BEQ @x
        JSR cput
        INY
        CPY #11
        BNE @e
@x:     RTS
w_basic:LDA cfg1_sh
        EOR #$20
        AND #$20
        JMP w_on
w_vbxe: LDA cfg1_sh
        AND #$03
        JMP w_dig
w_pokey:LDA cfg1_sh
        AND #$10
        BEQ @m
        LDA #<c_stereo
        LDX #>c_stereo
        JMP ctxt
@m:     LDA #<c_mono
        LDX #>c_mono
        JMP ctxt
w_speed:LDA spd_sh
        CMP #16
        BNE @d
        LDA #'1'
        JSR cput
        LDA #6
@d:     JMP w_dig
w_scan: LDA ctrl_sh
        AND #$10
        JMP w_on
w_joy:  LDA ctrl_sh
        AND #$04
w_on:   BEQ @off
        LDA #<c_on
        LDX #>c_on
        JMP ctxt
@off:   LDA #<c_off
        LDX #>c_off
        JMP ctxt
w_d0:   LDA #<CATPATH
        BEQ w_dir
w_d1:   LDA #<(CATPATH+$40)
        BNE w_dir
w_d2:   LDA #<(CATPATH+$80)
        BNE w_dir
w_d3:   LDA #<(CATPATH+$C0)
w_dir:  LDX #>CATPATH
        JMP ctxt
w_d4:   LDA #<CATP2             ; card 2
        BEQ w_dir2
w_d5:   LDA #<(CATP2+$40)
        BNE w_dir2
w_d6:   LDA #<(CATP2+$80)
        BNE w_dir2
w_d7:   LDA #<(CATP2+$C0)
w_dir2: LDX #>CATP2
        JMP ctxt

w_sdc:  LDA sdcard
        CLC
        ADC #'1'
        JMP cput

w_pad:  LDA cfg2_sh
        LSR A
        LSR A
        AND #$03
        ASL A
        TAX
        LDA padtx,X
        PHA
        LDA padtx+1,X
        TAX
        PLA
        JMP ctxt
padtx:  .word c_std, c_up, c_f3, c_cup
w_noup: LDA cfg2_sh
        AND #$20
        JMP w_on
w_dsnd: JSR dsnd
        BEQ @off
        LSR A
        BNE @hi
        LDA #<c_low
        LDX #>c_low
        JMP ctxt
@hi:    LDA #<c_high
        LDX #>c_high
        JMP ctxt
@off:   JMP w_on                ; Z = 1: OFF
c_low:  .asc "LOW"
        .byte 0
c_high: .asc "HIGH"
        .byte 0
w_dspd: LDA dspd
        CLC
        ADC #'1'
        JSR cput
        LDA #'X'
        JMP cput
w_vout: LDA cfg2_sh
        AND #$10
        BEQ @v
        LDA #<c_rgb
        LDX #>c_rgb
        JMP ctxt
@v:     LDA #<c_vga
        LDX #>c_vga
        JMP ctxt
c_vga:  .asc "VGA"
        .byte 0
c_rgb:  .asc "RGB"
        .byte 0
c_std:  .asc "STD"
        .byte 0
c_up:   .asc "UP"
        .byte 0
c_f3:   .asc "FIRE3"
        .byte 0
c_cup:  .asc "CUP"
        .byte 0
w_tape: LDX tspd
        LDA tapetxt,X
        JMP cput

c_head: .asc "; ATARI XE VBXE SETUP (WRITTEN BY THE OSD)"
        .byte 0
c_xl:   .asc "XL"
        .byte 0
c_800:  .asc "800"
        .byte 0
c_stereo:.asc "STEREO"
        .byte 0
c_mono: .asc "MONO"
        .byte 0
c_on:   .asc "ON"
        .byte 0
c_off:  .asc "OFF"
        .byte 0

; cfgsave: settings -> SETUP.CFG (menu closed after a change)
; Written only into the sector that still holds SETUP.CFG (start as at power-up or our
; header) and never after a read problem (wrlock): a wrong LBA must not hit FAT or MBR.
cfgsave:LDA #0
        STA cfgchg
        LDA sdok
        BEQ @x
        LDA wrlock
        BNE @x
        LDA cfgok               ; missing: created at power-up only
        BEQ @x
        JSR sysmnt
        BCS @x
        JSR cfglba
        JSR setbuf              ; the sector there now
        JSR rdsec
        BCS @x
        LDX #15
@s:     LDA BUF,X
        CMP CFGSIG,X
        BNE @h
        DEX
        BPL @s
        BMI @ok
@h:     LDX #15
@hc:    LDA BUF,X
        CMP c_head,X
        BNE @no
        DEX
        BPL @hc
@ok:    JSR cfgbuild
        JSR cfglba
        JSR cfgdst
        JSR wrsec
        BCS @x
        LDA cfgfix              ; short file: size in the directory entry := 512
        BEQ @x
        JMP cfgsize
@no:    LDA #1                  ; not SETUP.CFG: card in doubt
        STA wrlock
@x:     RTS

; cfglba: lba = first sector of SETUP.CFG
cfglba: LDX #3
@c:     LDA cfgcl,X
        STA clus,X
        DEX
        BPL @c
        JMP c2lba

; cfgsize: SETUP.CFG was shorter than 512 bytes: size 512 into its directory entry, if the
; entry is still the one read at power-up
cfgsize:LDX #3
@l:     LDA CFDLBA,X
        STA lba,X
        DEX
        BPL @l
        JSR setbuf
        JSR rdsec
        BCS @x
        LDA CFDOFF
        STA dp
        LDA CFDOFF+1
        STA dp+1
        LDA #<n_ent
        STA p3
        LDA #>n_ent
        STA p3+1
        JSR isname
        BNE @no
        LDY #11                 ; a file
        LDA (dp),Y
        AND #$18
        BNE @no
        LDX #3
@c:     LDY tabsrc,X
        LDA (dp),Y
        CMP cfgcl,X
        BNE @no
        DEX
        BPL @c
        LDY #28
        LDA #0
        STA (dp),Y
        INY
        LDA #2
        STA (dp),Y
        INY
        LDA #0
        STA (dp),Y
        INY
        STA (dp),Y
        LDA #0                  ; FATBUF is used for the check
        STA fvalid
        LDA #>FATBUF
        JSR wrcheck
        BCS @x
        LDA #0
        STA cfgfix
@x:     RTS
@no:    LDA #1
        STA wrlock
        RTS

n_ent:  .asc "SETUP   CFG"

; cfgcreate: new file SETUP.CFG in directory atdir. The order keeps the volume valid whenever
; the power fails: data into a free cluster, FAT entry in the copies, in the first FAT, directory entry.
cfgcreate:
        LDA wrlock
        ORA onefat
        BNE @no1
        LDA sdok
        BEQ @no1
        LDA sdsel
        CMP syssel
        BNE @no1
        JSR findslot
        BCS @no1
        JSR findfree
        BCS @no1
        LDX #3
@s:     LDA lba,X
        STA fsec,X
        DEX
        BPL @s
        ; ---- all FATs must agree; only the entry itself may already be "end of chain" in a
        ; copy (power failure of an earlier try)
        LDA nfat
        STA kfat
@cmp:   DEC kfat
        BEQ @same
        JSR fatk
        JSR setbuf
        JSR rdsec
        BCS @no1
        LDA fentp
        STA dp
        LDA fentp+1
        SEC
        SBC #>(FATBUF-BUF)
        STA dp+1
        LDY #3
        LDA (dp),Y
        AND #$0F
        STA hx
        DEY
        ORA (dp),Y
        DEY
        ORA (dp),Y
        DEY
        ORA (dp),Y
        BEQ @free
        LDY #2
        LDA hx
        ORA #$F0
        AND (dp),Y
        DEY
        AND (dp),Y
        DEY
        AND (dp),Y
        CMP #$FF
        BNE @doubt
@free:  LDY #3
@fc:    LDA (fentp),Y
        STA (dp),Y
        DEY
        BPL @fc
        LDA #>FATBUF
        STA vp+1
        JSR compare
        BEQ @cmp
@doubt: LDA #1
        STA wrlock
@no1:   SEC
        RTS

@same:  JSR cfgbuild            ; ---- 1. data
        JSR c2lba
        BCS @no1
        JSR cfgdst
        LDA #>BUF
        JSR wrcheck
        BCS @no1

        LDY #3                  ; ---- 2. FATs, the first one last
        LDA (fentp),Y
        ORA #$0F
        STA (fentp),Y
        LDA #$FF
@eoc:   DEY
        STA (fentp),Y
        BNE @eoc
        STY fvalid              ; Y = 0
        LDA nfat
        STA kfat
@fat:   DEC kfat
        JSR fatk
        LDA #<FATBUF
        STA dst
        LDA #>FATBUF
        STA dst+1
        LDA #>BUF
        JSR wrcheck
        BCS @no2
        LDA kfat
        BNE @fat

        LDX #3                  ; ---- 3. directory entry
@d:     LDA slotl,X
        STA lba,X
        DEX
        BPL @d
        JSR setbuf
        JSR rdsec
        BCS @no2
        LDY #0                  ; still free?
        LDA (slotp),Y
        CMP slotk
        BNE @doubt
        LDY #31
@e:     LDA cfgent,Y
        STA (slotp),Y
        DEY
        BPL @e
        LDX #3
@cl:    LDY tabsrc,X
        LDA clus,X
        STA (slotp),Y
        DEX
        BPL @cl
        LDA slotk               ; the end of the directory moves on by one entry
        BNE @w
        LDA slotp
        CMP #$E0
        BNE @z
        LDA slotp+1
        CMP #>(BUF+$100)
        BEQ @w                  ; (last entry of the sector: checked by findslot)
@z:     LDY #32
        LDA #0
        STA (slotp),Y
@w:     LDA #>FATBUF
        JSR wrcheck
        BCS @no2

        LDX #3
@r:     LDA clus,X
        STA cfgcl,X
        DEX
        BPL @r
        LDX #15
@g:     LDA CFGBUF,X
        STA CFGSIG,X
        DEX
        BPL @g
        LDA #0
        STA cfgmiss
        STA cfgfix
        LDA #1
        STA cfgok
        CLC
        RTS
@no2:   SEC
        RTS

; entry of the new file: archive, 2026-01-01 00:00, 512 bytes
cfgent: .asc "SETUP   CFG"
        .byte $20,0,0, 0,0, $21,$5C, $21,$5C, 0,0, 0,0, $21,$5C, 0,0, 0,2,0,0

; fatk: lba = sector fsec in FAT number kfat
fatk:   LDX #3
@c:     LDA fsec,X
        STA lba,X
        DEX
        BPL @c
        LDA kfat
        STA cnt
        LDX #lba
        LDY #fatsz
@a:     DEC cnt
        BMI @x
        JSR add4
        JMP @a
@x:     RTS

; findslot: first deleted or unused entry in directory atdir -> slotl, slotp, slotk.
; C = 1: no place, read error, or the name exists
findslot:
        JSR atclus
        LDA #<n_ent
        STA p3
        LDA #>n_ent
        STA p3+1
        LDA #1                  ; nothing found yet
        STA slotk
        JSR diropen
        BCS @x
@n:     JSR dirnext
        BCS @end
        LDY #0
        LDA (dp),Y
        BEQ @new
        CMP #$E5
        BEQ @del
        LDY #11                 ; name in use (file or directory)?
        LDA (dp),Y
        AND #$08
        BNE @n
        JSR isname
        BNE @n
@no:    SEC
        RTS
@del:   LDX slotk
        CPX #1
        BNE @n
        JSR @mark
        JMP @n
@new:   LDX slotk               ; end of the directory
        CPX #1
        BNE @ok
        JSR @mark
        LDA slotp               ; last entry of a sector: the next sector must be unused too
        CMP #$E0
        BNE @ok
        LDA slotp+1
        CMP #>(BUF+$100)
        BNE @ok
        JSR dirnext
        BCS @end
        LDY #0
        LDA (dp),Y
        BNE @no
@ok:    CLC
        RTS
@end:   CMP #0                  ; end of the chain, or an error?
        BNE @no
        LDA slotk
        CMP #1                  ; C = 0 only for the unused entry 0
        BEQ @no
        CLC
@x:     RTS
@mark:  STA slotk
        LDA dp
        STA slotp
        LDA dp+1
        STA slotp+1
        LDX #3
@m:     LDA lba,X
        STA slotl,X
        DEX
        BPL @m
        RTS

; findfree: clus = a free cluster, fentp = its entry in FATBUF, lba = that sector of the first FAT.
; The search starts at the hint of FSINFO, then once more from cluster 2
findfree:
        JSR hint
        BCS @all
        JSR @scan
        BCC @x
        CMP #0
        BNE @e                  ; read error
@all:   LDA wrlock              ; the card had an error meanwhile
        BNE @e
        LDX #clus
        JSR zero4
        LDA #2
        STA clus
@scan:  JSR fatent
        BCS @e
        LDX #0
@i:     LDA (fentp,X)           ; entry free?
        LDY #1
        ORA (fentp),Y
        INY
        ORA (fentp),Y
        BNE @nx
        INY
        LDA (fentp),Y
        AND #$0F
        BEQ @found
@nx:    INC clus
        BNE @c1
        INC clus+1
        BNE @c1
        INC clus+2
        BNE @c1
        INC clus+3
@c1:    LDA clus
        AND #$7F
        BEQ @sec                ; next sector of the FAT
        LDA fentp
        CLC
        ADC #4
        STA fentp
        BCC @i
        INC fentp+1
        BNE @i
@sec:   JSR chkcl
        BCC @scan
        LDA #0
        RTS                     ; C = 1
@found: JSR chkcl               ; entries behind the last cluster do not count
        BCC @x
        LDA #0
@x:     RTS
@e:     LDA #1
        SEC
        RTS

; hint: clus = next free cluster according to FSINFO. C = 1: no usable value
hint:   LDA fsinfo
        ORA fsinfo+1
        BEQ @no
        LDA fsinfo              ; must be a reserved sector
        CMP resv
        LDA fsinfo+1
        SBC resv+1
        BCS @no
        LDX #lba
        LDY #vlba
        JSR mov4
        LDA fsinfo
        STA wa
        LDA fsinfo+1
        STA wa+1
        LDA #0
        STA wa+2
        STA wa+3
        LDY #wa
        JSR add4
        JSR setbuf
        JSR rdsec
        BCS @no
        JSR sig55
        BNE @no
        LDX #3
@c:     LDA BUF,X
        CMP fsi1,X
        BNE @no
        LDA BUF+484,X
        CMP fsi2,X
        BNE @no
        LDA BUF+492,X
        STA clus,X
        DEX
        BPL @c
        JMP chkcl
@no:    SEC
        RTS
fsi1:   .asc "RRaA"
fsi2:   .asc "rrAa"
n_roms: .asc "ROMS       "

; ============================================================================
; Writing
; ============================================================================
; wrsec: 512 bytes (dst) -> sector lba, one attempt. C = 1 not written or in doubt; after a
; failure nothing is written any more (wrlock). Only sectors from the FAT to the end of the
; volume are accepted.
wrsec:  LDA wrlock
        BNE @no
        LDX #lba
        LDY #fatlba
        JSR cmp4
        BCC @lock
        LDY #volend
        JSR cmp4
        BCS @lock
        LDA #2
        STA sclkm
        JSR csel
        LDA #$58
        JSR cmdlba
        BCS @fail
        BNE @fail
        JSR spff
        LDA #$FE                ; data token
        JSR spx
        LDY #0
@p1:    LDA (dst),Y
        JSR spx
        INY
        BNE @p1
        INC dst+1
@p2:    LDA (dst),Y
        JSR spx
        INY
        BNE @p2
        DEC dst+1
        JSR spff                ; CRC, not checked by the card in SPI mode
        JSR spff
        LDX #16                 ; data response: xxx00101 = accepted
@r:     JSR spff
        CMP #$FF
        BNE @resp
        DEX
        BNE @r
        BEQ @fail
@resp:  AND #$1F
        CMP #$05
        BNE @fail
        LDA #36                 ; busy: more than 500 ms allowed
        JSR tmoset
@b:     JSR spff
        CMP #$FF
        BEQ @ok
        JSR tmochk
        BNE @b
@fail:  JSR cdes
@lock:  LDA #1
        STA wrlock
@no:    SEC
        RTS
@ok:    JSR cdes
        CLC
        RTS

; wrcheck: wrsec, then read the sector again into page A (512 bytes) and compare. Buffers start
; at a page, dst is kept. C = 1: failed (wrlock is set)
wrcheck:STA vp+1
        JSR wrsec
        BCS @x
        LDX dst+1               ; the data is at vp now, the sector goes to dst
        LDA vp+1
        STA dst+1
        STX vp+1
        LDA dst
        PHA
        LDA #0
        STA dst
        JSR rdsec
        LDA #0
        ROL A
        TAX                     ; X = 1 read error
        PLA
        STA dst
        TXA
        BNE @back
        JSR compare
        BEQ @back
        LDA #1
        STA wrlock
@back:  LDX vp+1
        STX dst+1
        CMP #1                  ; A = 0 the same, else 1
@x:     RTS

; compare: 512 bytes at page vp+1 and page dst+1. Z = 1 the same, else A = 1
compare:LDA dst
        PHA
        LDA #0
        STA dst
        STA vp
        TAY
        LDX #2
@c:     LDA (vp),Y
        CMP (dst),Y
        BNE @d
        INY
        BNE @c
        INC vp+1
        INC dst+1
        DEX
        BNE @c
        DEC vp+1
        DEC vp+1
        DEC dst+1
        DEC dst+1
        PLA
        STA dst
        LDA #0
        RTS
@d:     CPX #2                  ; difference: pointers back
        BEQ @d1
        DEC vp+1
        DEC dst+1
@d1:    PLA
        STA dst
        LDA #1
        RTS

; ============================================================================
; Data
; ============================================================================
; CAR type -> cart_logic mode (Atari800 cartridge.txt numbering)
cartab: .byte 1,$01, 2,$21, 3,$06, 8,$0D, 9,$0B, 10,$0A, 11,$08, 12,$30, 13,$31, 14,$32
        .byte 15,$04, 17,$0C, 21,$14, 22,$0E, 23,$33, 24,$34, 25,$35, 26,$28, 27,$29, 28,$2A
        .byte 29,$2B, 30,$2C, 31,$2D, 32,$2E, 33,$38, 34,$39, 35,$3A, 36,$3B, 37,$3C, 38,$3D
        .byte 40,$23, 41,$02, 42,$03, 43,$09, 44,$05, 45,$06, 46,$12, 54,$24, 55,$25, 56,$26
        .byte 57,$16, 58,$17, 59,$15, 60,$13, 67,$36, 68,$0C, 75,$10, 76,$0F
        .byte 104,$18, 105,$19, 106,$1A, 107,$1B, 108,$1C, 109,$1D, 110,$1E, 111,$1F, 112,$11
        .byte 0
; raw ROM: size (KB/256 = high byte) -> mode
rawsz:  .byte $08,$16, $10,$17, $20,$01, $40,$21, 0

ps2code:.byte 1,2,5,6,3,4,7
exts:   .asc "ATRCARROMBINXEXCAS"
dirname:.asc "ATARI      "
spdch:  .scr "124"
hexch:  .scr "0123456789"
        .byte 1,2,3,4,5,6
ent_eject:
        .asc "<EJECT> "
        .asc "   "
        .byte $FF
        .fill 20,0
ent_bi: .asc "<BUILT-I"
        .asc "N> "
        .byte $FF
        .fill 20,0

; lines of the menu: item numbers, $80 + n = heading n
mlines: .byte $80, 0, 1, 2, 3, 4, 5, 6, 7
        .byte $81, 8, 9
        .byte $82, 10, 11, 12
        .byte $83, 13, 14, 15, 16, 17, 18, 19
        .byte $84, 20, 21
        .byte $85, 22
heads:  .word h_0, h_1, h_2, h_3, h_4, h_5
h_0:    .byte 11
        .scr " START "
        .byte $FF
h_1:    .byte 9
        .scr " DISK DRIVE "
        .byte $FF
h_2:    .byte 10
        .scr " GAMEPADS "
        .byte $FF
h_3:    .byte 10
        .scr " COMPUTER "
        .byte $FF
h_4:    .byte 10
        .scr " PICTURE "
        .byte $FF
h_5:    .byte 12
        .scr " EXIT "
        .byte $FF
labels: .word l_cold, l_d1, l_d2, l_d3, l_d4, l_cart, l_cas
        .word l_sd, l_dspd, l_dsnd, l_pad, l_noup, l_swap, l_mach, l_os
        .word l_basic, l_ram, l_speed, l_vbxe, l_stereo, l_scan, l_vout, l_next
l_mach: .scr "MACHINE"
        .byte $FF
l_os:   .scr "OS"
        .byte $FF
l_d1:   .scr "D1:"
        .byte $FF
l_d2:   .scr "D2:"
        .byte $FF
l_d3:   .scr "D3:"
        .byte $FF
l_d4:   .scr "D4:"
        .byte $FF
l_cart: .scr "CARTRIDGE"
        .byte $FF
l_cas:  .scr "CASSETTE"
        .byte $FF
l_ram:  .scr "MEMORY"
        .byte $FF
l_vbxe: .scr "VBXE"
        .byte $FF
l_stereo:.scr "POKEY"
        .byte $FF
l_basic:.scr "BASIC"
        .byte $FF
l_speed:.scr "CPU SPEED"
        .byte $FF
l_scan: .scr "SCANLINES"
        .byte $FF
l_vout: .scr "VIDEO OUT"
        .byte $FF
l_dsnd: .scr "DISK SOUND"
        .byte $FF
l_dspd: .scr "DISK SPEED"
        .byte $FF
l_swap: .scr "SWAP JOYS"
        .byte $FF
l_pad:  .scr "PAD MODE"
        .byte $FF
l_noup: .scr "DISABLE UP"
        .byte $FF
l_sd:   .scr "SD CARD"
        .byte $FF
l_cold: .scr "COLD START"
        .byte $FF
l_next: .scr "EXIT TO NEXT"
        .byte $FF

s_ram:  .scr "64K         128K XE     320K COMPY  320K RAMBO  576K COMPY  576K RAMBO  1088K       "
s_vbxe: .scr "OFF         ON  $D640   ON  $D740   "
s_speed:.scr "1X          2X          4X          8X          16X         "
s_pad:  .scr "STANDARD    A=UP  C=F2  A=F3  C=F2  C=UP  A=F2  "
s_sdc:  .scr "1           2           "
s_vout: .scr "VGA 31KHZ   RGB 15KHZ   "
s_dsnd: .scr "OFF         LOW         HIGH        "
s_dspd: .scr "1X          2X          3X          "
s_ram8: .scr "8K          16K         32K         48K         52K         "
s_xl:   .scr "XL/XE"
        .byte $FF
s_800:  .scr "400/800"
        .byte $FF
s_alt:  .scr "ALTIRRA"
        .byte $FF
s_xlonly:.scr "XL/XE ONLY"
        .byte $FF
s_eject:.asc "<EJECT>"
        .byte 0
s_bin:  .asc "<BUILT-IN>"
        .byte 0
s_fdd:  .scr "FDD START"
        .byte $FF
s_empty:.scr "-"
        .byte $FF
s_on:   .scr "ON"
        .byte $FF
s_off:  .scr "OFF"
        .byte $FF
s_stereo:.scr "STEREO"
        .byte $FF
s_mono: .scr "MONO"
        .byte $FF
s_sure: .scr "ENTER AGAIN"
        .byte $FF

m_title:.byte 0,1
        .scr "ATARI XE VBXE   ZX NEXT  V0.3"
        .byte $FF, $FF
m_ltitle:.byte 0,6
        .scr "SELECT FILE"
        .byte $FF, 15,1
        .scr "ENTER LOAD  BREAK BACK"
        .byte $FF, $FF
m_cart: .scr "CAR:"
m_cas:  .scr "CAS:"
m_rom:  .scr "ROM:"
m_sd:   .byte 6,6
        .scr "READING SD CARD..."
        .byte $FF, $FF
m_sderr:.byte 14,1
        .scr "SD CARD ERROR"
        .byte $FF, $FF
m_load: .byte 6,6
        .scr "LOADING..."
        .byte $FF, $FF
m_rderr:.byte 14,1
        .scr "READ ERROR"
        .byte $FF, $FF
m_bad:  .byte 14,1
        .scr "NOT A VALID FILE"
        .byte $FF, $FF
m_big:  .byte 14,1
        .scr "FILE TOO LARGE"
        .byte $FF, $FF
m_casq: .byte 5,4
        .scr "CASSETTE INSERTED"
        .byte $FF, 8,4
        .scr "ENTER  BOOT FROM TAPE"
        .byte $FF, 10,4
        .scr "BREAK  INSERT ONLY"
        .byte $FF, 11,11
        .scr "(CLOAD OR RUN C:)"
        .byte $FF, $FF
m_rsz:  .byte 13,1
        .scr "WRONG ROM SIZE: OS XL 16K,"
        .byte $FF, 14,1
        .scr "OS 400/800 10K, BASIC 8K"
        .byte $FF, $FF
m_uns:  .byte 14,1
        .scr "CARTRIDGE TYPE NOT SUPPORTED"
        .byte $FF, $FF

; ---- BEGIN xexboot (generated by mkxexboot.py from xexboot.asm) ----
xexboot:
        .byte $00, $03, $00, $07, $1B, $08, $4C, $0F, $07, $00, $00, $00, $6C, $E0, $02, $AD
        .byte $09, $07, $8D, $28, $08, $AD, $0A, $07, $8D, $29, $08, $AD, $0B, $07, $8D, $2A
        .byte $08, $A9, $80, $8D, $2B, $08, $A9, $04, $8D, $2C, $08, $A9, $00, $8D, $2D, $08
        .byte $8D, $E0, $02, $8D, $E1, $02, $A9, $FF, $8D, $32, $08, $20, $BE, $07, $8D, $2E
        .byte $08, $20, $BE, $07, $8D, $2F, $08, $2D, $2E, $08, $C9, $FF, $F0, $ED, $20, $BE
        .byte $07, $8D, $30, $08, $20, $BE, $07, $8D, $31, $08, $2C, $32, $08, $10, $11, $A9
        .byte $00, $8D, $32, $08, $AD, $2E, $08, $8D, $E0, $02, $AD, $2F, $08, $8D, $E1, $02
        .byte $A9, $1B, $8D, $E2, $02, $A9, $08, $8D, $E3, $02, $AD, $2E, $08, $8D, $8A, $07
        .byte $AD, $2F, $08, $8D, $8B, $07, $20, $BE, $07, $8D, $FF, $FF, $AD, $8A, $07, $CD
        .byte $30, $08, $D0, $08, $AD, $8B, $07, $CD, $31, $08, $F0, $0B, $EE, $8A, $07, $D0
        .byte $E5, $EE, $8B, $07, $4C, $86, $07, $AD, $E2, $02, $C9, $1B, $D0, $07, $AD, $E3
        .byte $02, $C9, $08, $F0, $86, $20, $BB, $07, $4C, $3B, $07, $6C, $E2, $02, $AD, $28
        .byte $08, $0D, $29, $08, $0D, $2A, $08, $D0, $05, $68, $68, $4C, $0C, $07, $AD, $28
        .byte $08, $D0, $0B, $AD, $29, $08, $D0, $03, $CE, $2A, $08, $CE, $29, $08, $CE, $28
        .byte $08, $AE, $2B, $08, $10, $05, $20, $F4, $07, $A2, $00, $BD, $00, $04, $E8, $8E
        .byte $2B, $08, $18, $60, $A2, $0B, $BD, $1C, $08, $9D, $00, $03, $CA, $10, $F7, $AD
        .byte $2C, $08, $8D, $0A, $03, $AD, $2D, $08, $8D, $0B, $03, $20, $59, $E4, $AD, $03
        .byte $03, $30, $E1, $EE, $2C, $08, $D0, $03, $EE, $2D, $08, $60, $31, $01, $52, $40
        .byte $00, $04, $07, $00, $80, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
        .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
        .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
        .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
        .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
        .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
; ---- END xexboot ----

nmi:    RTI
        .org $FFFA
        .word nmi, reset, nmi

