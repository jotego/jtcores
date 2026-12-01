; Private NVI enable test: this CPU enables NVI in its FCW but keeps its own
; enable latch (6000) at 0, while the other CPU runs nvi.asm. Any NVI taken
; here means the latch is shared. The handler reports through the mailbox.
        cpu     z8002
        supmode on
        include "mbox.inc"

STACK   equ     8F00h

        org     0
        dw      0, 4000h, start
        org     18h
        dw      4000h, isr

        org     100h
start:  ld      r15,#STACK
        clr     r0
        ldctl   psapoff,r0
        clr     NVIEN
        ei      nvi
spin:   jr      spin

isr:    ld      MB_RESULT,#0BADEh
        iret
