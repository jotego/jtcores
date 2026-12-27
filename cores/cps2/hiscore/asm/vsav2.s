/* Vampire Savior 2: The Lord of Vampire, Japan 970913. */
        .equ    SCORE_PROFILE_ID,       21
        .equ    SCORE_RAM,              0x00fff426
        .equ    SCORE_PAYLOAD_WORDS,    224
        .equ    SCORE_EE_STOCK_FRAME,   0x000022fa
        .equ    SCORE_EE_STOCK_CLOCK,   0x00002328
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00002332
        .equ    SCORE_EE_STOCK_WAIT,    score_vsav2_wait
        .equ    SCORE_VERSUS_STOCK_WAIT, 0x000022c6
        .equ    SCORE_EE_BUSY_OFFSET,   0x0087
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .globl  vsav2_restore_entry
vsav2_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        jmp     0x000010cc

        .globl  score_serial_defaults
score_serial_defaults:
        jmp     0x00020362

/* Both native initials writes are complete here; retain the indexed update. */
        .globl  vsav2_completion_entry
vsav2_completion_entry:
        tst.b   0x03c0(%fp)
        beq.s   .vsav2_check_peer
        jsr     0x00013182
.vsav2_check_peer:
        move.w  %sr,-(%sp)
        move.l  %a0,-(%sp)
        lea     0x0800(%a5),%a0
        tst.b   0x0381(%fp)
        beq.s   .vsav2_peer_state
        lea     0x0400(%a5),%a0
.vsav2_peer_state:
        tst.b   0x0380(%a0)
        bne.s   .vsav2_save
        cmpi.w  #0x0802,0x0384(%a0)
        beq.s   .vsav2_defer
.vsav2_save:
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        bra     score_serial_save
.vsav2_defer:
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        rts

score_vsav2_wait:
        jsr     SCORE_VERSUS_STOCK_WAIT
        move.w  %d0,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-vampire.inc"
