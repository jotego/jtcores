; Test (b): both CPUs and the bench Z80 write at full speed, first to
; disjoint words, then to the same words. Each CPU checks its own region
; (no access lost); the bench checks every shared read against a shadow
; memory kept in bus order (no access mixed). Assemble with -D CPU=1 or 2.
        cpu     z8002
        supmode on
        include "mbox.inc"

        if CPU=1
BASE    equ     9000h           ; rvram, words 000-3FF
SEED    equ     1111h
        elseif
BASE    equ     0A000h          ; vvram, words 000-3FF
SEED    equ     2222h
        endif
SAME    equ     8800h           ; oram words 400-4FF, also used by the Z80
NPASS   equ     4

        org     0
        dw      0, 4000h, start

        org     100h
start:  ld      r5,#SEED
        ld      r9,#NPASS
pass:   ld      r1,#BASE
        ld      r3,#400h
fill:   ld      r0,r1
        xor     r0,r5
        ld      @r1,r0
        cp      r0,@r1
        jr      nz,fail1
        inc     r1,#2
        djnz    r3,fill
        ld      r1,#BASE
        ld      r3,#400h
chk:    ld      r0,r1
        xor     r0,r5
        cp      r0,@r1
        jr      nz,fail2
        inc     r1,#2
        djnz    r3,chk
; the same words: no check here, the bench shadow memory checks each read
        ld      r1,#SAME
        ld      r3,#100h
smw:   ld      r0,r1
        xor     r0,r5
        ld      @r1,r0
        ld      r2,@r1
        ldb     @r1,rh5
        ld      r2,@r1
        inc     r1,#2
        djnz    r3,smw
        inc     r5,#1
        djnz    r9,pass
        ld      MB_RESULT,#600Dh
done:   jr      done

fail1:  ld      MB_INFO,r1
        ld      MB_RESULT,#0BAD1h
        jr      done
fail2:  ld      MB_INFO,r1
        ld      MB_RESULT,#0BAD2h
        jr      done
