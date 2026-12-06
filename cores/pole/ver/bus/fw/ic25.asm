; PP2 IC25 (sub1 4000-5FFF, signed x unsigned 8-bit multiplier,
; pp.cpp:259-283). For pairs (s,u): read 4000+2s (loads s), 4200+2u (loads u
; and multiplies), then 4000+2s and 4200+2u again return the low and high
; bytes of the product. Checked against MULT. Run on sub1 with ic25 set.
        cpu     z8002
        supmode on
        include "mbox.inc"

        org     0
        dw      0, 4000h, start

        org     100h
start:  clr     r6              ; s
sloop:  clr     r7              ; u
uloop:  ld      r4,r6
        add     r4,r4           ; 2s
        ld      r5,r7
        add     r5,r5           ; 2u
        ldb     rl2,4000h(r4)   ; load s
        ldb     rl2,4200h(r5)   ; load u, multiply
        ldb     rl2,4000h(r4)   ; low byte
        ldb     rh2,4200h(r5)   ; high byte
        ; expected: (int8)s * u
        ld      r1,r6
        extsb   r1
        ld      r9,r7
        mult    rr0,r9          ; rr0 = r1 * r9, r1 low word
        cp      r1,r2
        jr      nz,fail
        add     r7,#23
        cp      r7,#256
        jr      c,uloop
        add     r6,#17
        cp      r6,#256
        jr      c,sloop
        ld      MB_RESULT,#600Dh
done:   jr      done

fail:   ld      MB_INFO,r6
        ld      MB_COUNT,r7
        ld      MB_RESULT,#0BAD1h
        jr      done
