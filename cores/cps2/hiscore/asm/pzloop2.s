/* Puzz Loop 2, Europe 010302. Stage, Panic and Power each keep ten rows. */
        .equ    SCORE_PROFILE_ID,       40
        .equ    SCORE_RAM,              0x00ff2caa
        .equ    SCORE_PAYLOAD_WORDS,    360
        .equ    SCORE_EE_STOCK_FRAME,   0x00a0f2
        .equ    SCORE_EE_STOCK_CLOCK,   0x00a120
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00a12a
        .equ    SCORE_EE_STOCK_WAIT,    pzloop2_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x003c
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* The display, qualifying sorter and results viewer can each be first to
 * initialize the same three banks. All call this single factory routine. */
        .globl  pzloop2_defaults
pzloop2_defaults:
score_serial_defaults:
        dbra    %d0,.next_bank
        bra     score_serial_restore
.next_bank:
        jmp     0x192374

/* The qualified player's initials are final after the native profanity
 * and cursor filtering. The three mode branches write different columns. */
        .globl  pzloop2_name
pzloop2_name:
        lea     0x196d02,%a1
        jsr     0x196a2e
        bra     score_serial_save

pzloop2_wait:
        jsr     0x00a0be
        move.w  %d0,%d1
        rts

/* Each 32-byte display row has eight score glyphs and sixteen label bytes.
 * Keep the four generated ordinal cells and the trailing spaces in RAM. */
score_record_address:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #12,%d1
        move.w  %d1,%d2
        lsl.w   #5,%d2
        swap    %d1
        add.w   %d1,%d1
        cmpi.w  #8,%d1
        bcs.s   .address
        addq.w  #4,%d1
.address:
        add.w   %d2,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* D3.W indexes the word; unused bits 16 and 17 carry the renderer's
 * leading-blank and ALL-result states until the next field begins. */
score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #12,%d1
        swap    %d1
        move.w  %d1,%d2
        cmpi.w  #4,%d2
        bcc.s   .labels
        tst.w   %d2
        bne.s   .digits
        bclr    #16,%d3
.digits:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .score_glyph
        bne     .bad
        move.b  %d0,%d1
        bsr.s   .score_glyph
        bne     .bad
        cmpi.w  #3,%d2
        bne     .good
        btst    #16,%d3
        bne     .good
        bra     .bad
.score_glyph:
        cmpi.b  #0x20,%d1
        bne.s   .number
        btst    #16,%d3
        beq     .good
        bra     .bad
.number:
        cmpi.b  #0x81,%d1
        bcs     .bad
        cmpi.b  #0x8a,%d1
        bhi     .bad
        cmpi.b  #0x81,%d1
        bne.s   .significant
        btst    #16,%d3
        beq     .bad
.significant:
        bset    #16,%d3
        bra     .good
.labels:
        cmpi.w  #120,%d3
        bcs.s   .label_pair
        cmpi.w  #11,%d2
        bne.s   .label_pair
        /* The native grade table yields A+/A-/A or the plain B through E. */
        cmpi.w  #0x418c,%d0
        beq     .good
        cmpi.w  #0x418d,%d0
        beq     .good
        cmpi.b  #0x20,%d0
        bne     .bad
        cmpi.w  #0x4120,%d0
        bcs     .bad
        cmpi.w  #0x4520,%d0
        bls     .good
        bra     .bad
.label_pair:
        subq.w  #4,%d2
        add.w   %d2,%d2
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .label
        bne     .bad
        addq.w  #1,%d2
        moveq   #0,%d1
        move.b  %d0,%d1
.label:
        cmpi.w  #120,%d3
        bcc     .panic_power
        cmpi.w  #6,%d2
        bcs     .space
        cmpi.w  #9,%d2
        bcs     .initial
        cmpi.w  #11,%d2
        bcs     .space
        bne.s   .stage_rest
        bclr    #17,%d3
        cmpi.b  #'A',%d1
        beq.s   .all_result
.stage_number:
        cmpi.b  #'1',%d1
        bcs     .bad
        cmpi.b  #'5',%d1
        bls     .good
        bra     .bad
.stage_rest:
        btst    #17,%d3
        bne.s   .stage_all
        cmpi.w  #12,%d2
        beq     .dash
        cmpi.w  #13,%d2
        beq.s   .stage_number
        cmpi.w  #15,%d2
        beq     .space
        cmpi.b  #'A',%d1
        bcs     .bad
        cmpi.b  #'I',%d1
        bls     .good
        bra     .bad
.stage_all:
        cmpi.w  #14,%d2
        bcs     .letter_l
        beq     .space
        cmpi.b  #0x24,%d1
        beq     .good
        bra     .space
.all_result:
        bset    #17,%d3
        bra     .good

.panic_power:
        /* Power places its name one cell earlier and prints four digits.
         * Panic prints two. Both can replace their count with ALL. */
        cmpi.w  #240,%d3
        bcc.s   .power
        cmpi.w  #6,%d2
        bcs.s   .space
        cmpi.w  #9,%d2
        bcs.s   .initial
        beq.s   .space
        cmpi.w  #10,%d2
        beq.s   .count_start
        cmpi.w  #12,%d2
        bcs.s   .count_l
        beq.s   .count_end
        bra.s   .space
.power:
        cmpi.w  #5,%d2
        bcs.s   .space
        cmpi.w  #8,%d2
        bcs.s   .initial
        beq.s   .space
        cmpi.w  #9,%d2
        beq.s   .count_start
        cmpi.w  #12,%d2
        bcs.s   .count_l
        bhi.s   .space
        btst    #17,%d3
        beq.s   .decimal
        bra.s   .space
.count_start:
        bclr    #17,%d3
        cmpi.b  #'A',%d1
        beq.s   .all_result
.decimal:
        cmpi.b  #'0',%d1
        bcs.s   .bad
        cmpi.b  #'9',%d1
        bls.s   .good
        bra.s   .bad
.count_l:
        btst    #17,%d3
        beq.s   .decimal
.letter_l:
        cmpi.b  #'L',%d1
        beq.s   .good
        bra.s   .bad
.count_end:
        btst    #17,%d3
        bne.s   .letter_l
.space:
        cmpi.b  #0x20,%d1
        beq.s   .good
        bra.s   .bad
.dash:
        cmpi.b  #0x2d,%d1
        beq.s   .good
        bra.s   .bad
.initial:
        /* The 48-cell keyboard at $193154 folds its two cursor controls
         * to space. Its punctuation includes ! ? # ' ( ) * + - and . */
        cmpi.b  #'A',%d1
        bcs.s   .digits_punctuation
        cmpi.b  #'Z',%d1
        bls.s   .good
        bra.s   .bad
.digits_punctuation:
        cmpi.b  #'0',%d1
        bcc.s   .digit_or_question
        cmpi.b  #0x20,%d1
        bcs.s   .bad
        move.l  %d2,-(%sp)
        move.l  #0x6f8b,%d2
        btst    %d1,%d2
        movem.l (%sp)+,%d2
        bne.s   .good
        bra.s   .bad
.digit_or_question:
        cmpi.b  #'9',%d1
        bls.s   .good
        cmpi.b  #0x3f,%d1
        bne.s   .bad
.good:
        moveq   #0,%d1
        rts
.bad:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
