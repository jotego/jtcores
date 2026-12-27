; Test (d): NVI. Count one interrupt per frame for 8 frames, then make the
; handler longer than a frame: sub1 must lose exactly one VBLANK per
; handler, sub2 (short handler) none. The enable latches are private.
        cpu     z8002
        supmode on
        include "mbox.inc"

        if CPU=1
STACK   equ     8700h
DELAY   equ     7000            ; 11 clocks each: 77000 clocks, 1.5 frames
        elseif
STACK   equ     8F00h
DELAY   equ     1000            ; 11000 clocks
        endif

        org     0
        dw      0, 4000h, start
        org     18h
        dw      4000h, isr      ; NVI program status (PSAP=0)

        org     100h
start:  ld      r15,#STACK
        clr     r0
        ldctl   psapoff,r0
        clr     r10
        clr     r11
        ld      NVIEN,#1
        ei      nvi
w1:     cp      r10,#8
        jr      nz,w1
        ld      MB_COUNT,r10
        ld      r11,#1
        clr     r10
w2:     cp      r10,#4
        jr      nz,w2
        ld      MB_COUNT,r10
        ld      MB_RESULT,#600Dh
done:   jr      done

isr:    clr     NVIEN           ; disable and acknowledge
        inc     r10,#1
        ld      MB_MARK,r10
        test    r11
        jr      z,isr_end
        ld      r3,#DELAY
dly:    djnz    r3,dly
isr_end:
        ld      NVIEN,#1
        iret
