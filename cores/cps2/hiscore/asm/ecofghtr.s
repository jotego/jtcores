/* Eco Fighters, World 931203. */
        .equ    SCORE_PROFILE_ID,       38
        .equ    SCORE_RAM,              0x00ff0338
        .equ    SCORE_BEST_RAM,         0x00ff8106
        .equ    SCORE_PAYLOAD_WORDS,    52
        .equ    SCORE_EE_STOCK_FRAME,   0x006794
        .equ    SCORE_EE_STOCK_CLOCK,   0x0067bc
        .equ    SCORE_EE_STOCK_OUTPUT,  0x0067ca
        .equ    SCORE_EE_STOCK_WAIT,    0x006766
        .equ    SCORE_EE_BUSY_OFFSET,   -0x7c19
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    CONTROL_PORT,           0x00804040

/* The initializer has just filled every row. Replay the separate best
 * score seed before restoring both score fields. */
        .globl  _ecofghtr_restore_exit
_ecofghtr_restore_exit:
score_serial_defaults:
        move.l  #0x00050000,0x0106(%a5)
        bsr     score_serial_restore
        jmp     0x000174

/* The name filter and row write are complete. Let the other player
 * finish first if both name editors own a ranking entry. */
        .globl  _ecofghtr_completion_exit
_ecofghtr_completion_exit:
        tst.b   0x001a(%a6)
        bne.s   .check_first_player
        cmpi.b  #8,0x0cd2(%a5)
        beq.s   .finish_without_save
        bra.s   .finish_and_save
.check_first_player:
        cmpi.b  #8,0x0702(%a5)
        beq.s   .finish_without_save
.finish_and_save:
        move.w  #-1,0x007c(%a6)
        bra     score_serial_save
.finish_without_save:
        move.w  #-1,0x007c(%a6)
        rts

/* The IRQ writes the same port for cabinet outputs and input selection.
 * While the score transfer owns the pins, preserve each write's CCR
 * and continue the native handler. The lock is the padding byte in the
 * native ranking swap buffer, outside all ten persistent rows. */
        .globl  _ecofghtr_irq_output
_ecofghtr_irq_output:
        cmpi.b  #1,SCORE_EE_BUSY_OFFSET(%a5)
        beq.s   .skip_output
        move.w  %d0,CONTROL_PORT
        jmp     0x00106a
.skip_output:
        tst.w   %d0
        jmp     0x00106a

        .globl  _ecofghtr_irq_first_input
_ecofghtr_irq_first_input:
        cmpi.b  #1,SCORE_EE_BUSY_OFFSET(%a5)
        beq.s   .skip_first_input
        move.b  #0x0f,CONTROL_PORT
        jmp     0x001126
.skip_first_input:
        tst.b   SCORE_EE_BUSY_OFFSET(%a5)
        jmp     0x001126

        .globl  _ecofghtr_irq_second_input
_ecofghtr_irq_second_input:
        cmpi.b  #1,SCORE_EE_BUSY_OFFSET(%a5)
        beq.s   .skip_second_input
        move.b  #0x0e,CONTROL_PORT
        jmp     0x001140
.skip_second_input:
        tst.b   SCORE_EE_BUSY_OFFSET(%a5)
        jmp     0x001140

/* Keep the rank, three glyph cells, score and stage. Native insertion
 * moves the six zero padding bytes as part of the 16-byte row. */
score_record_address:
        moveq   #0,%d1
        move.w  %d3,%d1
        cmpi.w  #50,%d1
        bcc.s   .best_score
        divu.w  #5,%d1
        move.w  %d1,%d2
        lsl.w   #4,%d2
        swap    %d1
        add.w   %d1,%d1
        add.w   %d2,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts
.best_score:
        add.w   %d1,%d1
        lea     SCORE_BEST_RAM-100,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        cmpi.w  #50,%d1
        bcc.s   .score
        divu.w  #5,%d1
        swap    %d1
        tst.w   %d1
        beq.s   .rank_and_glyph
        cmpi.w  #1,%d1
        beq.s   .two_glyphs
        cmpi.w  #4,%d1
        beq.s   .stage
.score:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.w  #0x9090,%d1
        bhi.s   .invalid
        cmpi.b  #0x90,%d1
        bhi.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.w  #0x0909,%d1
        bhi.s   .invalid
        cmpi.b  #9,%d1
        bls.s   .valid
        bra.s   .invalid
.rank_and_glyph:
        cmpi.w  #0x0921,%d0
        bhi.s   .invalid
        bra.s   .low_glyph
.two_glyphs:
        cmpi.w  #0x2121,%d0
        bhi.s   .invalid
.low_glyph:
        cmpi.b  #33,%d0
        bls.s   .valid
        bra.s   .invalid
.stage:
        cmpi.w  #7,%d0
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
