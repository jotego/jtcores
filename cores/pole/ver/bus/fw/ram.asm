; Test (a): RAM test of 8000-AFFF without using RAM (no stack, registers only)
; Run with one CPU out of reset. Word patterns address^5A5A and its
; complement, then byte writes to both lanes checked with word and byte reads.
        cpu     z8002
        supmode on
        include "mbox.inc"

        org     0
        dw      0, 4000h, start

        org     100h
start:  ld      r5,#5A5Ah
pass:   ld      r1,#8000h
        ld      r3,#1800h
wfill:  ld      r0,r1
        xor     r0,r5
        ld      @r1,r0
        inc     r1,#2
        djnz    r3,wfill
        ld      r1,#8000h
        ld      r3,#1800h
wchk:   ld      r0,r1
        xor     r0,r5
        cp      r0,@r1
        jr      nz,fail1
        inc     r1,#2
        djnz    r3,wchk
        com     r5
        cp      r5,#0A5A5h
        jr      z,pass
; byte lanes: even byte <- A7-0^3C, odd byte <- A15-8^C3
        ld      r1,#8000h
        ld      r3,#1800h
bfill:  ld      r0,r1
        xor     r0,#0C33Ch
        ldb     @r1,rl0
        inc     r1,#1
        ldb     @r1,rh0
        inc     r1,#1
        djnz    r3,bfill
        ld      r1,#8000h
        ld      r3,#1800h
bchk:   ld      r0,r1
        xor     r0,#0C33Ch
        ld      r2,r0
        sll     r2,#8
        srl     r0,#8
        or      r2,r0           ; expected word
        cp      r2,@r1
        jr      nz,fail2
        clr     r4
        ldb     rl4,@r1         ; even byte
        ld      r7,r2
        srl     r7,#8
        cp      r4,r7
        jr      nz,fail3
        inc     r1,#1
        clr     r4
        ldb     rl4,@r1         ; odd byte
        ld      r7,r2
        and     r7,#0FFh
        cp      r4,r7
        jr      nz,fail3
        inc     r1,#1
        djnz    r3,bchk
        ld      MB_RESULT,#600Dh
done:   jr      done

fail1:  ld      MB_INFO,r1
        ld      MB_RESULT,#0BAD1h
        jr      done
fail2:  ld      MB_INFO,r1
        ld      MB_RESULT,#0BAD2h
        jr      done
fail3:  ld      MB_INFO,r1
        ld      MB_RESULT,#0BAD3h
        jr      done
