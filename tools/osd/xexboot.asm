; ============================================================================
; xexboot: Atari side XEX loader, boot sectors 1-3 of the virtual disk that the
; OSD firmware builds from a XEX file (osd_a8.asm, loadxex):
;
;   sectors 1-3   this loader (384 bytes, loaded by the OS to $0700)
;   sectors 4...  the XEX file, raw, 128 bytes per sector
;
; The firmware patches the file length into "len" (offset 9..11).
; The loader reads the sectors through SIOV (D1:), parses the segments, calls
; INITAD after every segment that set it and finally jumps to RUNAD (default:
; start of the first segment). Uses $0400-$047F as sector buffer and
; $0700-$087F for itself, no zero page.
;
; Assembled by mkxexboot.py into the firmware (block between the markers).
; ============================================================================
RUNAD   = $02E0
INITAD  = $02E2
DDEVIC  = $0300
DSTATS  = $0303
DAUX1   = $030A
DAUX2   = $030B
SIOV    = $E459
SECBUF  = $0400

        .org $0700
        .byte 0, 3                      ; boot flag, 3 sectors
        .word $0700, initrts            ; load address, DOSINI
        JMP start                       ; $0706: called by the OS
len:    .byte 0, 0, 0                   ; $0709: XEX length (patched)

done:   JMP (RUNAD)                     ; end of the file: run

start:  LDA len
        STA rem
        LDA len+1
        STA rem+1
        LDA len+2
        STA rem+2
        LDA #$80                        ; sector buffer empty
        STA bi
        LDA #4
        STA sec
        LDA #0
        STA sec+1
        STA RUNAD
        STA RUNAD+1
        LDA #$FF
        STA first

seg:    JSR getb
        STA st
        JSR getb
        STA st+1
        AND st
        CMP #$FF                        ; $FFFF header: skip
        BEQ seg
        JSR getb
        STA en
        JSR getb
        STA en+1
        BIT first                       ; first segment: default run address
        BPL @nf
        LDA #0
        STA first
        LDA st
        STA RUNAD
        LDA st+1
        STA RUNAD+1
@nf:    LDA #<initrts
        STA INITAD
        LDA #>initrts
        STA INITAD+1
        LDA st
        STA stp+1
        LDA st+1
        STA stp+2
dat:    JSR getb
stp:    STA $FFFF                       ; address patched per byte
        LDA stp+1
        CMP en
        BNE @inc
        LDA stp+2
        CMP en+1
        BEQ segend
@inc:   INC stp+1
        BNE dat
        INC stp+2
        JMP dat

segend: LDA INITAD                      ; INITAD set by this segment?
        CMP #<initrts
        BNE @ini
        LDA INITAD+1
        CMP #>initrts
        BEQ seg
@ini:   JSR doinit
        JMP seg

doinit: JMP (INITAD)


; getb: next byte of the file -> A; at the end of the file: run (done)
getb:   LDA rem
        ORA rem+1
        ORA rem+2
        BNE @h
        PLA                             ; end of the file: drop the return address, run
        PLA
        JMP done
@h:     LDA rem
        BNE @d0
        LDA rem+1
        BNE @d1
        DEC rem+2
@d1:    DEC rem+1
@d0:    DEC rem
        LDX bi
        BPL @have
        JSR rdsec
        LDX #0
@have:  LDA SECBUF,X
        INX
        STX bi
        CLC
        RTS

; rdsec: sector sec -> SECBUF (retries on error), sec++
rdsec:  LDX #11
@c:     LDA dcb,X
        STA DDEVIC,X
        DEX
        BPL @c
        LDA sec
        STA DAUX1
        LDA sec+1
        STA DAUX2
        JSR SIOV
        LDA DSTATS
        BMI rdsec
        INC sec
        BNE initrts
        INC sec+1
initrts:RTS

dcb:    .byte $31, 1, $52, $40, <SECBUF, >SECBUF, 7, 0, 128, 0, 0, 0

rem:    .byte 0, 0, 0
bi:     .byte 0
sec:    .byte 0, 0
st:     .byte 0, 0
en:     .byte 0, 0
first:  .byte 0
