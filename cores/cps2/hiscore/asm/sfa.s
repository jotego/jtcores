/* Street Fighter Alpha, exactly the Europe 950727 main revision. */
        .equ    SCORE_EE_STOCK_FRAME,     0xbaf0
        .equ    SCORE_EE_STOCK_CLOCK,     0xbb1e
        .equ    SCORE_EE_STOCK_OUTPUT,    0xbb28
        .equ    SCORE_EE_STOCK_WAIT,      sfa_wait
        .equ    SCORE_EE_BUSY_OFFSET,      0x1cc
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS,   1

        .equ    SCORE_PROFILE_ID,            15
        .equ    SFA_SCORE_RAM,        0x00ffaea4
        .equ    SFA_STORED_ROW_WORDS,          6
        .equ    SCORE_PAYLOAD_WORDS,     10*SFA_STORED_ROW_WORDS

        .globl  sfa_restore_entry
sfa_restore_entry:
score_serial_defaults:
        jsr     0xdef0
        bsr     score_serial_restore
        jmp     0x1078

/* Preserve both native writes and wait for any other qualified editor. */
        .globl  sfa_completion_entry
sfa_completion_entry:
        jsr     0x962a
        jsr     0x9674
        move.w  %sr,-(%sp)
        move.l  %a0,-(%sp)
        tst.b   0x00a1(%fp)
        bne.s   .other_is_first
        lea     0x0400(%fp),%a0
        bra.s   .other_player
.other_is_first:
        lea     -0x0400(%fp),%a0
.other_player:
        tst.b   0x00fc(%a0)
        bgt.s   .completion_done
        tst.b   0x00fd(%a0)
        bgt.s   .completion_done
        bsr     score_serial_save
.completion_done:
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        rts

sfa_wait:
        jsr     0xbabc
        move.w  %d0,%d1
        rts

/* Omit the ordinal prefix that the game installs independently. */
score_record_address:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #SFA_STORED_ROW_WORDS,%d1
        lsl.w   #4,%d1
        lea     SFA_SCORE_RAM,%a0
        adda.w  %d1,%a0
        swap    %d1
        add.w   %d1,%d1
        adda.w  %d1,%a0
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #SFA_STORED_ROW_WORDS,%d1
        swap    %d1
        tst.w   %d1
        beq.s   .leading_digit
        cmpi.w  #2,%d1
        bcs.s   .bcd_word
        beq.s   .two_glyphs
        subq.w  #3,%d1
        beq.s   .glyph_portrait
        cmpi.w  #2,%d1
        bne.s   .valid
        /* The ranking screen uses even offsets into its stage table. */
        cmpi.w  #0x18ff,%d0
        bhi.s   .invalid
        btst    #8,%d0
        bne.s   .invalid
        bra.s   .valid
.leading_digit:
        /* The native accumulator saturates at $09999999. */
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
.two_glyphs:
        move.b  %d0,%d1
        bsr.s   .glyph
        bne.s   .invalid
        bra.s   .high_glyph
.glyph_portrait:
        cmpi.b  #12,%d0
        bhi.s   .invalid
.high_glyph:
        move.w  %d0,%d1
        lsr.w   #8,%d1
.glyph:
        cmpi.b  #0x20,%d1
        beq.s   .valid
        cmpi.b  #0x26,%d1
        beq.s   .valid
        cmpi.b  #0x2e,%d1
        beq.s   .valid
        cmpi.b  #0x3f,%d1
        beq.s   .valid
        subi.b  #0x30,%d1
        cmpi.b  #9,%d1
        bls.s   .valid
        subi.b  #0x11,%d1
        cmpi.b  #25,%d1
        bls.s   .valid
        bra.s   .invalid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
