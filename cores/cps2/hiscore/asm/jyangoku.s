/* Jyangokushi: Haoh no Saihai, exact stock Japan 990527 set. */
        .equ    SCORE_EE_STOCK_FRAME,     0x2314
        .equ    SCORE_EE_STOCK_CLOCK,     0x2342
        .equ    SCORE_EE_STOCK_OUTPUT,    0x234c
        .equ    SCORE_EE_STOCK_WAIT,      jyangoku_wait
        .equ    SCORE_EE_BUSY_OFFSET,       0x87
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS,   1

        .equ    SCORE_PROFILE_ID,            12
        .equ    JYANGOKU_RAM,         0x00ffcc20
        .equ    JYANGOKU_ROWS,                 5
        .equ    JYANGOKU_STORED_WORDS,         6
        .equ    SCORE_PAYLOAD_WORDS, JYANGOKU_ROWS*JYANGOKU_STORED_WORDS

/* Run the native default conversion first. This also clears the four
 * transient bytes that the EEPROM payload omits from each row. */
        .globl  jyangoku_restore_entry
jyangoku_restore_entry:
score_serial_defaults:
        jsr     0x0001d1da
        bsr     score_serial_restore
        jmp     0x00001020

/* Replay the native name write at the selected ranking slot. */
        .globl  jyangoku_completion_entry
jyangoku_completion_entry:
        move.l  0x0168(%fp),0x0000(%a0,%d0.w)
        bsr     score_serial_save
        jmp     0x0001d30e

jyangoku_wait:
        jsr     0x22e0
        move.w  %d0,%d1
        rts

score_record_address:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #JYANGOKU_STORED_WORDS,%d1
        lsl.w   #4,%d1
        lea     JYANGOKU_RAM,%a0
        adda.w  %d1,%a0
        swap    %d1
        add.w   %d1,%d1
        adda.w  %d1,%a0
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #JYANGOKU_STORED_WORDS,%d1
        swap    %d1
        tst.w   %d1
        beq.s   .two_glyphs
        subq.w  #1,%d1
        beq.s   .glyph_delimiter
        subq.w  #1,%d1
        beq.s   .leading_digit
        subq.w  #1,%d1
        beq.s   .bcd_word
        subq.w  #1,%d1
        bne.s   .valid
        /* The first context byte indexes the four portrait tile pairs. */
        cmpi.w  #0x03ff,%d0
        bhi.s   .invalid
        bra.s   .valid
.two_glyphs:
        cmpi.b  #0x2d,%d0
        bhi.s   .invalid
        bra.s   .high_glyph
.glyph_delimiter:
        cmpi.b  #0x2d,%d0
        bne.s   .invalid
.high_glyph:
        /* The native finalizer converts $2E and higher to space $2D. */
        cmpi.w  #0x2dff,%d0
        bhi.s   .invalid
        bra.s   .valid
.leading_digit:
        /* The native score accumulator caps at $09999999. */
        cmpi.w  #0x09ff,%d0
        bhi.s   .invalid
.bcd_word:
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
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
