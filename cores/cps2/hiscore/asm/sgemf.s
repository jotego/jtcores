/* Super Gem Fighter Mini Mix, USA 970904. Two five-row ranking tables. */
        .equ    SCORE_PROFILE_ID,       26
        .equ    SCORE_RAM,              0x00fff23a
        .equ    SCORE_BANK_WORDS,       40
        .equ    SCORE_PAYLOAD_WORDS,    2*SCORE_BANK_WORDS
        .equ    SCORE_EE_STOCK_FRAME,   0x0020d0
        .equ    SCORE_EE_STOCK_CLOCK,   0x0020fe
        .equ    SCORE_EE_STOCK_OUTPUT,  0x002108
        .equ    SCORE_EE_STOCK_WAIT,    sgemf_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x0107
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .globl  sgemf_defaults
sgemf_defaults:
score_serial_defaults:
        dbra    %d6,.default_row
        bra     score_serial_restore
.default_row:
        jmp     0x01cf8e

/* The first name store is complete. Update the independent wins ranking and
 * preserve the comparison flags when it missed. A peer can still be editing
 * either table and the row indices move independently after an insertion. */
        .globl  sgemf_name_store
sgemf_name_store:
        moveq   #0,%d0
        move.b  0x3fd(%a6),%d0
        lea     0x728a(%a5),%a0
        cmpi.b  #6,%d0
        bcc.s   .win_missed
        lsl.w   #4,%d0
        move.l  0x3f8(%a6),4(%a0,%d0.w)
        move.w  %sr,-(%sp)
        bra.s   .peer
.win_missed:
        move.w  %sr,-(%sp)
        cmpi.b  #6,0x3fc(%a6)
        bcc.s   .skip
.peer:
        move.l  %a0,-(%sp)
        lea     0x400(%a5),%a0
        tst.b   0x382(%a6)
        bne.s   .peer_state
        lea     0x800(%a5),%a0
.peer_state:
        tst.b   0x380(%a0)
        bne.s   .save
        cmpi.w  #0x0802,0x384(%a0)
        bne.s   .save
        cmpi.w  #0x0606,0x3fc(%a0)
        bne.s   .editing
.save:
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        bra     score_serial_save
.editing:
        movea.l (%sp)+,%a0
.skip:
        move.w  (%sp)+,%ccr
        rts

sgemf_wait:
        jsr     0x00209c
        move.w  %d0,%d1
        rts

score_record_address:
        move.w  %d3,%d1
        lea     SCORE_RAM,%a0
        cmpi.w  #SCORE_BANK_WORDS,%d1
        bcs.s   .bank
        subi.w  #SCORE_BANK_WORDS,%d1
        lea     0x00fff29a,%a0
.bank:
        add.w   %d1,%d1
        adda.w  %d1,%a0
        rts

/* Each bank has the same row format. Scores and wins are packed BCD.
 * The native editor stores three glyphs and $2d. The picker supplies one
 * of twelve fighters and four palettes. Four trailing bytes remain zero. */
score_record_validate:
        move.w  %d3,%d1
        andi.w  #7,%d1
        tst.w   %d1
        beq.s   .score_high
        cmpi.w  #2,%d1
        bcs.s   .bcd
        beq.s   .first_glyphs
        cmpi.w  #3,%d1
        beq.s   .last_glyph
        cmpi.w  #4,%d1
        beq.s   .fighter
        cmpi.w  #5,%d1
        beq.s   .wins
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
        cmpi.b  #3,%d0
        bhi.s   .invalid
        cmpi.w  #0x0b03,%d0
        bls.s   .valid
        bra.s   .invalid
.wins:
        cmpi.w  #0x0099,%d0
        bhi.s   .invalid
        bra.s   .bcd
.score_high:
        cmpi.w  #0x0999,%d0
        bhi.s   .invalid
.bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .invalid
        cmpi.w  #0x9090,%d1
        bhi.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .invalid
        cmpi.w  #0x0909,%d1
        bls.s   .valid
        bra.s   .invalid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
