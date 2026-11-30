; jtz8000 bring-up program. Assemble with ASL (see sim.sh).
; "; @n" gives the Zilog cycle count of each instruction (zilog_cycles.csv)
; "; @n/m" gives the count when taken/not taken.
        cpu     z8002
        supmode on

        org     0
        dw      0, 4800h, start     ; reset FCW (system, NVIE) and PC
        org     18h
        dw      4000h, nvi_isr      ; NVI program status (PSAP=0)

        org     100h
start:  ld      r15,#8000h          ; @7
        ld      r0,#1234h           ; @7
        ld      r1,r0               ; @3
        ldb     rl2,#56h            ; @5
        ld      r3,#data            ; @7
        ld      r7,#2               ; @7
        ld      r4,@r3              ; @7
        ld      r5,data             ; @9
        ld      r6,data(r7)         ; @10
        ld      r8,#var             ; @7
        ld      @r8,r0              ; @8
        ld      var+2,r1            ; @11
        ld      var+2(r7),r6        ; @12
        ld      r9,var+4            ; @9
        add     r0,r1               ; @4
        add     r0,#1               ; @7
        add     r0,@r3              ; @7
        add     r0,data             ; @9
        add     r0,data(r7)         ; @10
        ldb     rh1,@r3             ; @7
        addb    rl1,#3              ; @7
        ldb     rh2,data+3          ; @9
        sub     r5,r1               ; @4
        and     r6,#0ff0h           ; @7
        or      r6,r2               ; @4
        xor     r6,#0ffffh          ; @7
        cp      r6,#5509h           ; @7
        jp      nz,bad              ; @7
        jp      z,ok1               ; @7
bad:    halt
ok1:    ld      r10,#3              ; @7
loop:   add     r10,#0ffffh         ; @7
        jr      nz,loop             ; @6
        ldb     var+1,rl2           ; @11
        ld      r11,var             ; @9
waitme: ld      r12,data            ; @9
        ld      r13,#0              ; @7
spin:   ld      r14,r13             ; @3
        cp      r13,#0              ; @7
        jr      z,spin              ; @6
        halt                        ; unimplemented: ends the simulation

nvi_isr:
        ld      r13,#0abcdh         ; @7
        jr      spin                ; @6

data:   dw      5555h, 0aaaah
var:    dw      0, 0, 0
