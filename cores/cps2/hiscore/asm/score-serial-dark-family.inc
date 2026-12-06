/* Shared CPS2 family adapter for the six-word rank records used by DSTLK/NWARR.
 * D3 maps words 0..29 to five native rows and 30..35 to the independent best.
 * The first two words are seven-digit BCD (0x09999999 max); words 2..3 are
 * three editor glyphs plus the native NUL/space terminator; trailing words
 * retain the binary win count and opaque native metadata.
 */
score_record_address:
        move.w  %d3,%d1
        cmpi.w  #30,%d1
        bcs   .score_score_row
        subi.w  #30,%d1
        lea     SCORE_AUX_RAM,%a0
        bra   .score_address_add
.score_score_row:
        lea     SCORE_RAM,%a0
.score_address_add:
        add.w   %d1,%d1
        adda.w  %d1,%a0
        rts

/* Validate BCD score words and initials; keep the two metadata words opaque. */
score_record_validate:
        move.w  %d0,-(%sp)
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #6,%d1
        swap    %d1
        cmpi.w  #4,%d1
        bcc   .score_valid
        cmpi.w  #2,%d1
        bcs   .score_score_bcd
        beq   .score_glyph_pair
        bra   .score_glyph_space
.score_score_bcd:
        tst.w   %d1
        bne   .score_bcd_check
        move.w  %d0,%d2
        andi.w  #0xf000,%d2
        bne   .score_invalid
.score_bcd_check:
        move.w  %d0,%d2
        bsr   .score_bcd_word
        tst.w   %d1
        bne   .score_invalid
        bra   .score_valid
.score_bcd_word:
        moveq   #0,%d1
        move.w  %d2,%d1
        andi.w  #0xf000,%d1
        cmpi.w  #0x9000,%d1
        bhi   .score_bcd_bad
        move.w  %d2,%d1
        andi.w  #0x0f00,%d1
        cmpi.w  #0x0900,%d1
        bhi   .score_bcd_bad
        move.w  %d2,%d1
        andi.w  #0x00f0,%d1
        cmpi.w  #0x0090,%d1
        bhi   .score_bcd_bad
        move.w  %d2,%d1
        andi.w  #0x000f,%d1
        cmpi.w  #0x0009,%d1
        bhi   .score_bcd_bad
        moveq   #0,%d1
        rts
.score_bcd_bad:
        moveq   #1,%d1
        rts
.score_glyph_pair:
        move.w  %d0,%d2
        lsr.w   #8,%d2
        bsr   .score_glyph
        tst.w   %d1
        bne   .score_invalid
        move.b  %d0,%d2
        bsr   .score_glyph
        tst.w   %d1
        bne   .score_invalid
        bra   .score_valid
.score_glyph_space:
        move.w  %d0,%d2
        lsr.w   #8,%d2
        bsr   .score_glyph
        tst.w   %d1
        bne   .score_invalid
        tst.b   %d0
        beq   .score_valid
        cmpi.b  #0x20,%d0
        bne   .score_invalid
        bra   .score_valid
.score_glyph:
        cmpi.w  #0x20,%d2
        beq   .score_glyph_ok
        cmpi.w  #0x2e,%d2
        beq   .score_glyph_ok
        cmpi.w  #0x2c,%d2
        beq   .score_glyph_ok
        cmpi.w  #0x26,%d2
        beq   .score_glyph_ok
        cmpi.w  #0x41,%d2
        bcs   .score_glyph_bad
        cmpi.w  #0x5a,%d2
        bhi   .score_glyph_bad
.score_glyph_ok:
        moveq   #0,%d1
        rts
.score_glyph_bad:
        moveq   #1,%d1
        rts
.score_valid:
        moveq   #0,%d1
        bra   .score_validate_done
.score_invalid:
        moveq   #1,%d1
.score_validate_done:
        move.w  (%sp)+,%d0
        tst.w   %d1
        rts
