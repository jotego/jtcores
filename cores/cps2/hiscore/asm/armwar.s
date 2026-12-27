/* Armored Warriors, Europe 941024. */
        .equ    SCORE_PROFILE_ID,       28
        .equ    SCORE_RAM,              0x00ff27d6
        .equ    SCORE_PAYLOAD_WORDS,    300
        .equ    SCORE_EE_STOCK_FRAME,   0x000eabea
        .equ    SCORE_EE_STOCK_CLOCK,   0x000eac14
        .equ    SCORE_EE_STOCK_OUTPUT,  0x000eac26
        .equ    SCORE_EE_STOCK_WAIT,    armwar_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x00eb
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xffbf
        .equ    SCORE_EE_DI_SET_MASK,   0x0010
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xffef

/* Finish the native copy loop, then choose the initial ranking page for the
 * current mode before restoring. */
        .globl  score_serial_defaults
        .globl  armwar_defaults_exit
score_serial_defaults:
armwar_defaults_exit:
        dbra    %d0,.another_default_row
        move.l  %a0,-(%sp)
        lea     -0x5598(%a5),%a0
        move.w  #0x0080,(%a0)
        tst.b   0x00d6(%a5)
        bne.s   .restore
        move.w  #0x0100,(%a0)
.restore:
        movea.l (%sp)+,%a0
        bra     score_serial_restore
.another_default_row:
        jmp     0x00001042

/* Native finalizer at 1C830 writes the completed five glyphs, character
 * selector, flag and mode. Its caller then advances the current ranking page. */
        .globl  armwar_finalized
armwar_finalized:
        addq.b  #2,0x01a2(%a0)
        bra     score_serial_save

/* The native busy routine returns D0=0 on ready, D0=1 on timeout. The shared
 * serial writer consumes that status in D1. */
armwar_wait:
        jsr     0x000eabb4
        move.w  %d0,%d1
        rts

/* Fifty complete twelve-byte rows: eight packed-BCD score digits, five
 * native glyph IDs, character slot, native completion flag, and mode. */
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
        cmpi.w  #2,%d1
        bcs.s   .score
        cmpi.w  #4,%d1
        bcs.s   .two_glyphs
        beq.s   .glyph_slot
        bra.s   .flag_mode

.score:
        /* All eight native score nibbles are packed BCD. */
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
        bra.s   .valid

.two_glyphs:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .glyph_check
        bne.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        bsr.s   .glyph_check
        bne.s   .invalid
        bra.s   .valid

.glyph_slot:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .glyph_check
        bne.s   .invalid
        /* Character selector is a four-byte-scaled native character ID. */
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        andi.w  #0x0003,%d1
        bne.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        cmpi.w  #0x003c,%d1
        bhi.s   .invalid
        bra.s   .valid

.flag_mode:
        /* The native insertion initializes the completion flag to one;
         * untouched defaults carry zero. The low byte is the page/mode ID. */
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #1,%d1
        bhi.s   .invalid
        /* Bit 4 of the low mode byte is set only while an initials editor
         * owns this row. Reject the entire snapshot until all seats finish. */
        btst    #4,%d0
        bne.s   .invalid
        bra.s   .valid

.glyph_check:
        cmpi.w  #0x0056,%d1
        bhi.s   .invalid
        btst    #0,%d1
        bne.s   .invalid
        cmpi.w  #0x0054,%d1
        beq.s   .invalid
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts
.valid:
        moveq   #0,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
