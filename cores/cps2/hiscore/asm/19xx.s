/* 19XX: The War Against Destiny, Europe 960104. */
        .equ    SCORE_PROFILE_ID,       24
        .equ    SCORE_RAM,              0x00ff0442
        .equ    SCORE_LEAD_METADATA,    0x00ff04d2
        .equ    SCORE_BEST_RAM,         0x00ff4dca
        .equ    SCORE_PAYLOAD_WORDS,    70
        .equ    SCORE_EE_STOCK_FRAME,   0x014132
        .equ    SCORE_EE_STOCK_CLOCK,   0x014160
        .equ    SCORE_EE_STOCK_OUTPUT,  0x014172
        .equ    SCORE_EE_STOCK_WAIT,    0x0140fc
        .equ    SCORE_EE_BUSY_OFFSET,   -0x3295
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xffbf
        .equ    SCORE_EE_DI_SET_MASK,   0x0010
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xffef

        .globl  _19xx_restore_exit
_19xx_restore_exit:
score_serial_defaults:
        dbra    %d0,.another_default_row
        bra     score_serial_restore
.another_default_row:
        jmp     0x08f412

/* The display exit clears the candidate flags for all ten finalized rows.
 * Check these before replaying the native clears, including the first one
 * replaced by our hook. This exit also runs during unqualified cycles. */
        .globl  _19xx_completion_exit
_19xx_completion_exit:
        move.w  %sr,-(%sp)
        movem.l %d0/%a0,-(%sp)
        lea     SCORE_RAM,%a0
        moveq   #9,%d0
.check_row:
        tst.b   10(%a0)
        bmi.s   .qualifying_exit
        lea     12(%a0),%a0
        dbra    %d0,.check_row
        movem.l (%sp)+,%d0/%a0
        move.w  (%sp)+,%ccr
        andi.w  #0x1fff,-0x7bb4(%a5)
        jmp     0x08f004
.qualifying_exit:
        movem.l (%sp)+,%d0/%a0
        move.w  (%sp)+,%ccr
        andi.w  #0x1fff,-0x7bb4(%a5)
        jsr     0x08f004
        bra     score_serial_save

/* The two native staging rows between the main and lead-run tables are
 * rebuilt on each candidate insertion. */
score_record_address:
        move.w  %d3,%d1
        lea     SCORE_RAM,%a0
        cmpi.w  #60,%d1
        bcs.s   .mapped_base
        lea     SCORE_LEAD_METADATA-120,%a0
        cmpi.w  #68,%d1
        bcs.s   .mapped_base
        lea     SCORE_BEST_RAM-136,%a0
.mapped_base:
        add.w   %d1,%d1
        adda.w  %d1,%a0
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        cmpi.w  #60,%d1
        bcs.s   .main_rows
        cmpi.w  #68,%d1
        bcs.s   .lead_percentage
        bra.s   .packed_score
.main_rows:
        divu.w  #6,%d1
        swap    %d1
        cmpi.w  #3,%d1
        bcs.s   .name_glyph
        cmpi.w  #5,%d1
        beq.s   .player_metadata
.packed_score:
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
.lead_percentage:
        /* Seven stage percentages and the overall rate are packed BCD 0-100. */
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
        cmpi.w  #0x0100,%d0
        bhi.s   .invalid
        bra.s   .valid
.name_glyph:
        cmpi.w  #71,%d0
        bls.s   .valid
        cmpi.w  #0xffff,%d0
        beq.s   .valid
        bra.s   .invalid
.player_metadata:
        cmpi.b  #29,%d0
        bhi.s   .invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        andi.w  #0xffef,%d1
        cmpi.w  #2,%d1
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
