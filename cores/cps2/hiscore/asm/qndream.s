/* Quiz Nanairo Dreams, Japan 960826. */
        .equ    SCORE_PROFILE_ID,       22
        .equ    SCORE_RAM,              0x00ff40b2
        .equ    SCORE_PAYLOAD_WORDS,    110
        .equ    SCORE_EE_STOCK_FRAME,   0x0303ae
        .equ    SCORE_EE_STOCK_CLOCK,   0x0303d6
        .equ    SCORE_EE_STOCK_OUTPUT,  0x0303e0
        .equ    SCORE_EE_STOCK_WAIT,    qndream_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x4633
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* Restore only after the native default loop finishes. */
        .globl  qndream_restore_exit
qndream_restore_exit:
score_serial_defaults:
        dbra    %d6,.default_row
        bra     score_serial_restore
.default_row:
        jmp     0x00e184

/* A0 points immediately after the final row copied by the native sorter.
 * The eleventh slot is only a staging row. Drop the native stack frame
 * before entering the saver and preserve the original CCR. */
        .globl  qndream_completion_exit
qndream_completion_exit:
        move.w  %sr,-(%sp)
        lea     -0x3e72(%a5),%a2
        cmpa.l  %a2,%a0
        bhi.s   .no_rank_change
        move.w  (%sp)+,%ccr
        movem.l (%sp)+,%d0-%d6/%a0-%a2
        bra     score_serial_save
.no_rank_change:
        move.w  (%sp)+,%ccr
        movem.l (%sp)+,%d0-%d6/%a0-%a2
        rts

qndream_wait:
        jsr     0x03037a
        move.w  %d0,%d1
        rts

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* Four score digit pairs, four Japanese tile words, owner/mode, then
 * three count digits followed by a zero byte. */
score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #11,%d1
        swap    %d1
        cmpi.w  #4,%d1
        bcs.s   .digit_pair
        cmpi.w  #8,%d1
        bcs.s   .glyph
        beq.s   .owner_mode
        cmpi.w  #9,%d1
        beq.s   .digit_pair
        tst.b   %d0
        bne.s   .invalid
.digit_pair:
        cmpi.b  #9,%d0
        bhi.s   .invalid
        cmpi.w  #0x0909,%d0
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts
.owner_mode:
        tst.b   %d0
        bne.s   .campaign
        cmpi.w  #0x0100,%d0
        bls.s   .valid
        bra.s   .invalid
.campaign:
        cmpi.b  #1,%d0
        bne.s   .invalid
        cmpi.w  #0x0701,%d0
        bls.s   .valid
        bra.s   .invalid
.glyph:
        tst.w   %d0
        beq.s   .valid
        cmpi.w  #9,%d0
        beq.s   .valid
        cmpi.w  #0x1c,%d0
        beq.s   .valid
        cmpi.w  #0xc0,%d0
        bcs.s   .invalid
        cmpi.w  #0xc9,%d0
        bls.s   .valid
        move.w  %d0,%d1
        cmpi.w  #0x171,%d1
        bcs.s   .base_script
        subi.w  #0x60,%d1
.base_script:
        cmpi.w  #0x111,%d1
        bcs.s   .invalid
        cmpi.w  #0x15d,%d1
        bls.s   .valid
        cmpi.w  #0x15f,%d1
        beq.s   .valid
        cmpi.w  #0x162,%d1
        beq.s   .valid
        cmpi.w  #0x163,%d1
        beq.s   .valid
        bra.s   .invalid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
