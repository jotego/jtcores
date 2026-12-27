/* Mighty! Pang, main Europe 001010 set. */
        .equ    SCORE_EE_STOCK_FRAME,     0x31f4
        .equ    SCORE_EE_STOCK_CLOCK,     0x3222
        .equ    SCORE_EE_STOCK_OUTPUT,    0x322c
        .equ    SCORE_EE_STOCK_WAIT,      mpang_wait
        .equ    SCORE_EE_BUSY_OFFSET,       0x4f
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS,   1

        .equ    SCORE_PROFILE_ID,            17
        .equ    MPANG_SCORE_RAM,      0x00ff817c
        .equ    SCORE_PAYLOAD_WORDS,      60*4

/* Native defaults populate all three adjacent twenty-row tables. */
        .globl  mpang_restore_exit
mpang_restore_exit:
score_serial_defaults:
        dbra    %d7,.copy_more
        bsr     score_serial_restore
        rts
.copy_more:
        jmp     0x28c6c

/* Publish after the native editor closes. A second eligible editor in
 * state 4 must finish before its staged row can enter the record. */
        .globl  mpang_completion_exit
mpang_completion_exit:
        move.w  #6,0x20(%a4)
        move.l  %a0,-(%sp)
        lea     0x045c(%a5),%a0
        cmpa.l  %a4,%a0
        bne.s   .other_editor
        lea     0x04dc(%a5),%a0
.other_editor:
        cmpi.w  #4,0x20(%a0)
        bne.s   .save
        cmpi.b  #20,0x47(%a0)
        bcs.s   .continue
.save:
        bsr     score_serial_save
.continue:
        movea.l (%sp)+,%a0
        jmp     0x229a0

mpang_wait:
        jsr     0x31c0
        move.w  %d0,%d1
        rts

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     MPANG_SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        move.w  %d3,%d1
        andi.w  #3,%d1
        beq.s   .leading_digit
        cmpi.w  #2,%d1
        bcs.s   .bcd_word
        bne.s   .third_glyph
        move.b  %d0,%d1
        bsr.s   .glyph
        bne.s   .invalid
.third_glyph:
        /* The low byte of word three is the stock stage and flag. */
        move.w  %d0,%d1
        lsr.w   #8,%d1
.glyph:
        cmpi.b  #0x20,%d1
        beq.s   .valid
        cmpi.b  #0x21,%d1
        beq.s   .valid
        cmpi.b  #0x2d,%d1
        beq.s   .valid
        cmpi.b  #0x3f,%d1
        beq.s   .valid
        cmpi.b  #0x60,%d1
        beq.s   .valid
        subi.b  #0x30,%d1
        cmpi.b  #9,%d1
        bls.s   .valid
        subi.b  #0x11,%d1
        cmpi.b  #25,%d1
        bls.s   .valid
        bra.s   .invalid
.leading_digit:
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
