/* Dimahoo, Europe 000121. */
        .equ    SCORE_PROFILE_ID,       37
        .equ    SCORE_RAM,              0x00928586
        .equ    SCORE_PAYLOAD_WORDS,    30
        .equ    SCORE_EE_STOCK_FRAME,   0x011996
        .equ    SCORE_EE_STOCK_CLOCK,   0x0119be
        .equ    SCORE_EE_STOCK_OUTPUT,  0x0119c8
        .equ    SCORE_EE_BUSY_OFFSET,   0x09fd
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .set    SCORE_EE_STOCK_WAIT,    score_dimahoo_wait

/* Boot seeds ten rows. The display and sorter use the first five. Wait
 * for the full native loop so the unused rows also retain their defaults. */
        .globl  _dimahoo_restore_exit
_dimahoo_restore_exit:
score_serial_defaults:
        dbra    %d7,.more_defaults
        bra     score_serial_restore
.more_defaults:
        jmp     0x04072c

/* Native completion has already inserted the score and all metadata. */
        .globl  _dimahoo_completion_exit
_dimahoo_completion_exit:
        move.l  8(%a6),4(%a0)
        bra     score_serial_save

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #6,%d1
        swap    %d1
        tst.w   %d1
        beq.s   .character
        cmpi.w  #1,%d1
        beq.s   .stage
        cmpi.w  #3,%d1
        bls.s   .glyph_pair
        bra.s   .valid                  /* Native score is binary. */
.character:
        cmpi.b  #7,%d0
        bls.s   .valid
        bra.s   .invalid
.stage:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #0xff,%d1              /* Completion. */
        beq.s   .valid
        cmpi.w  #11,%d1                 /* Two loops of six stages. */
        bls.s   .valid
        bra.s   .invalid
/* Stock commits all four editor bytes and can write glyph 58 when
 * replacing its editing commands. The renderer uses the first three. */
.glyph_pair:
        cmpi.b  #58,%d0
        bhi.s   .invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #58,%d1
        bls.s   .valid
        bra.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

score_dimahoo_wait:
        jsr     0x011962
        move.w  %d0,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
