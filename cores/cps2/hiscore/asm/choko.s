/* Janpai Puzzle Choukou, exact stock Japan 010820 set. */
        .equ    SCORE_EE_STOCK_FRAME,  0x0b7a
        .equ    SCORE_EE_STOCK_CLOCK,  0x0ba8
        .equ    SCORE_EE_STOCK_OUTPUT, 0x0bb2
        .equ    SCORE_EE_STOCK_WAIT,   choko_wait
        .equ    SCORE_EE_BUSY_OFFSET,  0x005f
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .equ    SCORE_PROFILE_ID,    11
        .equ    CHOKO_RAM,           0x00ff501e
        .equ    SCORE_PAYLOAD_WORDS, 25

/* The terminal DBF follows the last of 25 native row copies. Replay it so
 * D0 and the condition codes match the stock path, then restore before RTS. */
        .globl  choko_restore_exit
choko_restore_exit:
score_serial_defaults:
        dbra    %d0,.loop_again
        bsr     score_serial_restore
        rts
.loop_again:
        jmp     0x0003655c

/* Native finalizer reaches $3616C with state 60 only after its filtered name
 * has been written. Replay the state decrement/branch and save that exit. */
        .globl  choko_completion_entry
choko_completion_entry:
        cmpi.w  #60,0x0006(%a5)
        bne     .completion_other_state
        subq.w  #1,0x0006(%a5)
        bmi     .completion_advance
        bsr     score_serial_save
        jmp     0x00036174
.completion_other_state:
        subq.w  #1,0x0006(%a5)
        bmi     .completion_advance
        jmp     0x00036174
.completion_advance:
        jmp     0x00035d2c


/* Choko's native ready poll returns 0/-1 in D0. */
choko_wait:
        jsr     0x0b46
        move.w  %d0,%d1
        rts

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     CHOKO_RAM,%a0
        adda.w  %d1,%a0
        rts

/* The editor's three glyphs are followed by either stock A or editor space. */
score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #5,%d1
        swap    %d1
        tst.w   %d1
        beq.s   .choko_leading_digit
        subq.w  #1,%d1
        beq.s   .choko_bcd
        subq.w  #1,%d1
        beq.s   .choko_two_glyphs
        subq.w  #1,%d1
        beq.s   .choko_glyph_pad
        cmpi.b  #1,%d0
        bhi.s   .choko_invalid_word
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #9,%d1
        bhi.s   .choko_invalid_word
        bra.s   .choko_valid_word
.choko_leading_digit:
        cmpi.w  #0x09ff,%d0
        bhi.s   .choko_invalid_word
.choko_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .choko_invalid_word
        cmpi.w  #0x9090,%d1
        bhi.s   .choko_invalid_word
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .choko_invalid_word
        cmpi.w  #0x0909,%d1
        bhi.s   .choko_invalid_word
.choko_valid_word:
        moveq   #0,%d1
        rts
.choko_invalid_word:
        moveq   #1,%d1
        rts
.choko_two_glyphs:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .choko_glyph
        bne.s   .choko_invalid_word
        move.b  %d0,%d1
        bra.s   .choko_glyph
.choko_glyph_pad:
        cmpi.b  #0x20,%d0
        beq.s   .choko_high_glyph
        cmpi.b  #0x41,%d0
        bne.s   .choko_invalid_word
.choko_high_glyph:
        move.w  %d0,%d1
        lsr.w   #8,%d1
.choko_glyph:
        /* Glyph presence bits for ASCII $20-$3F, $40-$5F and $60-$7F.
         * Register BTST reduces the index modulo 32. */
        moveq   #0,%d2
        move.b  %d1,%d2
        subi.b  #0x20,%d2
        cmpi.b  #0x60,%d2
        bcc.s   .choko_invalid_word
        move.l  #0x03ff1f6b,%d1
        cmpi.b  #0x20,%d2
        bcs.s   .choko_glyph_bit
        move.l  #0x2fffffff,%d1
        cmpi.b  #0x40,%d2
        bcs.s   .choko_glyph_bit
        move.l  #0x00604c00,%d1
.choko_glyph_bit:
        btst    %d2,%d1
        beq.s   .choko_invalid_word
        bra.s   .choko_valid_word

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
