/* Mars Matrix: Hyper Solid Shooting, USA 000412. */
        .equ    SCORE_PROFILE_ID,       29
        .equ    SCORE_RAM,              0x00ff0104
        .equ    SCORE_BEST_RAM,         0x00ff4988
        .equ    SCORE_PAYLOAD_WORDS,    163
        .equ    SCORE_EE_BUSY_ADDRESS,  0x0092e002
        .equ    SCORE_EE_STOCK_FRAME,   score_mmatrix_frame
        .equ    SCORE_EE_STOCK_CLOCK,   score_mmatrix_clock
        .equ    SCORE_EE_STOCK_OUTPUT,  score_mmatrix_output
        .equ    SCORE_EE_STOCK_WAIT,    score_mmatrix_wait
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xbfff
        .equ    SCORE_EE_DI_SET_MASK,   0x1000
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xefff

/* The native $11A73A path installs the twenty rows first. A later actor
 * seeds the separate best score. Restore after that actor's final word so
 * neither native initializer overwrites persisted records. */
        .globl  mmatrix_best_restore_entry
mmatrix_best_restore_entry:
        bsr     score_serial_restore
        jsr     0x001604fe
        andi.b  #0,0x0016(%fp)
        jmp     0x00160056

        .globl  score_serial_defaults
        .set    score_serial_defaults,mmatrix_best_restore_entry

/* The stock finalizer inserts a completed name at $162850.  Resume at the
 * first instruction after its native ranking call once persistence returns. */
        .globl  mmatrix_completion_entry
mmatrix_completion_entry:
        jsr     0x0011a7a6
        bmi.s   .mmatrix_resume_finalizer
        bsr     score_serial_save
.mmatrix_resume_finalizer:
        jmp     0x00162856

score_mmatrix_frame:
        exg     %d0,%d2
        move.w  %d4,%d1
        jsr     0x001512b4
        exg     %d0,%d2
        rts

score_mmatrix_clock:
        exg     %d0,%d2
        jsr     0x0015132c
        exg     %d0,%d2
        rts

score_mmatrix_output:
        exg     %d0,%d2
        jsr     0x0015133e
        exg     %d0,%d2
        rts

/* The native wait signals N on timeout and leaves CS asserted. */
score_mmatrix_wait:
        exg     %d0,%d2
        jsr     0x001512e8
        exg     %d0,%d2
        smi     %d1
        andi.w  #1,%d1
        rts

score_record_address:
        move.w  %d3,%d1
        cmpi.w  #160,%d1
        bcs.s   .mmatrix_row_address
        subi.w  #160,%d1
        add.w   %d1,%d1
        lea     SCORE_BEST_RAM,%a0
        adda.w  %d1,%a0
        rts
.mmatrix_row_address:
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* The row is 3 native ASCII initials, NUL/space padding, six BCD score
 * bytes, a four-byte native tiebreaker and two opaque native fields. The
 * separate best score is six BCD bytes. */
score_record_validate:
        move.w  %d3,%d1
        cmpi.w  #160,%d1
        bcc.s   .mmatrix_bcd
        andi.w  #7,%d1
        cmpi.w  #2,%d1
        bcc.s   .mmatrix_row_tail
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #0x20,%d1
        bcs.s   .mmatrix_invalid
        cmpi.w  #0x5d,%d1
        bhi.s   .mmatrix_invalid
        btst    #0,%d3
        bne.s   .mmatrix_padding
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        cmpi.w  #0x20,%d1
        bcs.s   .mmatrix_invalid
        cmpi.w  #0x5d,%d1
        bhi.s   .mmatrix_invalid
        bra.s   .mmatrix_valid
.mmatrix_padding:
        tst.b   %d0
        beq.s   .mmatrix_valid
        cmpi.b  #0x20,%d0
        beq.s   .mmatrix_valid
        cmpi.b  #0x5c,%d0
        beq.s   .mmatrix_valid
        cmpi.b  #0x5d,%d0
        bne.s   .mmatrix_invalid
        bra.s   .mmatrix_valid
.mmatrix_row_tail:
        cmpi.w  #5,%d1
        bcs.s   .mmatrix_bcd
        bra.s   .mmatrix_valid
.mmatrix_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .mmatrix_invalid
        cmpi.w  #0x9090,%d1
        bhi.s   .mmatrix_invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .mmatrix_invalid
        cmpi.w  #0x0909,%d1
        bhi.s   .mmatrix_invalid
.mmatrix_valid:
        moveq   #0,%d1
        rts
.mmatrix_invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
