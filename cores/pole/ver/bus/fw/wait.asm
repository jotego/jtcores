; Test (c): loops of known length on the shared bus and on ROM. The bench
; times the markers. With one CPU, model A predicts 0 wait states per
; access when the loop length is even and 1 when it is odd (doc/bus.md).
        cpu     z8002
        supmode on
        include "mbox.inc"

        if CPU=1
SHA     equ     8000h
        elseif
SHA     equ     8002h
        endif
ROMA    equ     0100h
K       equ     256

        org     0
        dw      0, 4000h, start

        org     100h
start:  ld      r1,#SHA
        ld      r6,#ROMA
        ld      MB_MARK,#1
        ld      r3,#K
l1:     ld      r2,@r1          ; 7, shared read   loop 18 (even)
        djnz    r3,l1           ; 11
        ld      MB_MARK,#2
        ld      r3,#K
l2:     ld      r2,@r6          ; 7, ROM read      loop 18
        djnz    r3,l2
        ld      MB_MARK,#3
        ld      r3,#K
l3:     ld      r2,@r1          ; 7, shared read   loop 21 (odd)
        ld      r4,r5           ; 3
        djnz    r3,l3           ; 11
        ld      MB_MARK,#4
        ld      r3,#K
l4:     ld      r2,@r6          ; ROM read         loop 21
        ld      r4,r5
        djnz    r3,l4
        ld      MB_MARK,#5
        ld      r3,#K
l5:     ld      @r1,r2          ; 8, shared write  loop 19 (odd)
        djnz    r3,l5
        ld      MB_MARK,#6
        ld      r3,#K
l6:     ld      @r1,r2          ; 8, shared write  loop 22 (even)
        ld      r4,r5           ; 3
        djnz    r3,l6
        ld      MB_MARK,#7
        ld      r3,#K
l7:     ld      r2,@r1          ; 7+7, two shared reads 9 cycles apart
        ld      r2,@r1
        djnz    r3,l7           ; loop 25 (odd)
        ld      MB_MARK,#8
        ld      MB_RESULT,#600Dh
done:   jr      done
