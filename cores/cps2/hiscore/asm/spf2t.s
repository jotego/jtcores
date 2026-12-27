/* Super Puzzle Fighter II Turbo, Europe 960529. Five 16-byte ranking rows. */
        .equ    SCORE_PROFILE_ID,       25
        .equ    SCORE_RAM,              0x00ffd7aa
        .equ    SCORE_PAYLOAD_WORDS,    40
        .equ    SCORE_EE_STOCK_FRAME,   0x01e7da
        .equ    SCORE_EE_STOCK_CLOCK,   0x01e808
        .equ    SCORE_EE_STOCK_OUTPUT,  0x01e812
        .equ    SCORE_EE_STOCK_WAIT,    spf2t_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x0087
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .globl  spf2t_defaults
spf2t_defaults:
score_serial_defaults:
        dbra    %d6,.default_row
        bra     score_serial_restore
.default_row:
        jmp     0x01782a

/* Only the native editor for a retained row reaches this name store. A
 * second editor can still own a provisional row, unless it has slipped to
 * rank six. Its finalizer will save both names after the last edit. */
        .globl  spf2t_name_store
spf2t_name_store:
        move.l  0xf0(%a6),4(%a0,%d0.w)
        move.w  %sr,-(%sp)
        move.l  %a0,-(%sp)
        lea     0x300(%a5),%a0
        tst.b   0x81(%a6)
        bne.s   .peer
        lea     0x700(%a5),%a0
.peer:
        tst.b   0x80(%a0)
        bne.s   .save
        cmpi.w  #0x0802,0x84(%a0)
        bne.s   .save
        tst.b   0xf4(%a0)
        beq.s   .save
        cmpi.b  #6,0xf4(%a0)
        bcc.s   .save
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        rts
.save:
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        bra     score_serial_save

spf2t_wait:
        jsr     0x01e7a6
        move.w  %d0,%d1
        rts

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* The sorter compares unsigned 32-bit binary scores. The first three
 * initials are glyph indices, followed by the editor's fixed terminator.
 * The last eight bytes identify the fighter, palette, stage and difficulty,
 * then the best chain and gem counts and two unused bytes. */
score_record_validate:
        move.w  %d3,%d1
        andi.w  #7,%d1
        cmpi.w  #2,%d1
        bcs.s   .valid
        beq.s   .first_glyphs
        cmpi.w  #3,%d1
        beq.s   .last_glyph
        cmpi.w  #4,%d1
        beq.s   .fighter
        cmpi.w  #5,%d1
        beq.s   .stage
        cmpi.w  #6,%d1
        beq.s   .counts
        tst.w   %d0
        bne.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts
.first_glyphs:
        cmpi.b  #45,%d0
        bhi.s   .invalid
        bra.s   .glyph_range
.last_glyph:
        cmpi.b  #45,%d0
        bne.s   .invalid
.glyph_range:
        cmpi.w  #0x2d2d,%d0
        bls.s   .valid
        bra.s   .invalid
.fighter:
        cmpi.b  #1,%d0
        bhi.s   .invalid
        cmpi.w  #0x0a01,%d0
        bls.s   .valid
        bra.s   .invalid
.stage:
        btst    #8,%d0
        bne.s   .invalid
        cmpi.b  #2,%d0
        bhi.s   .invalid
        cmpi.w  #0x1402,%d0
        bls.s   .valid
        bra.s   .invalid
.counts:
        tst.b   %d0
        bmi.s   .invalid
        tst.w   %d0
        bpl.s   .valid
        bra.s   .invalid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
