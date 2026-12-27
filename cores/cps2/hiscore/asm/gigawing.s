/* Giga Wing, USA 990222. */
        .equ    SCORE_PROFILE_ID,       39
        .equ    SCORE_RAM,              0x00ff70e4
        .equ    SCORE_PAYLOAD_WORDS,    180
        .equ    SCORE_NAME_TILES,        0x0651fa
        .equ    SCORE_EE_STOCK_FRAME,   0x0014f8
        .equ    SCORE_EE_STOCK_CLOCK,   0x001520
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00152a
        .equ    SCORE_EE_BUSY_OFFSET,   -0x5e4b
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .set    SCORE_EE_STOCK_WAIT,    score_gigawing_wait

/* Restore after the last of the four native ranking arrays is filled. */
        .globl  _gigawing_restore_exit
_gigawing_restore_exit:
score_serial_defaults:
        dbra    %d7,.more_defaults
        bra     score_serial_restore
.more_defaults:
        jmp     0x06532e

/* Supply the left and right glyph-shift arguments, then call the native
 * shift before saving the score, pilot and stage. */
        .globl  _gigawing_completion_exit
_gigawing_completion_exit:
        move.w  0x0040(%a6),%d1
        lea     -0x0e7c(%a5),%a0
        jsr     0x065100
        bra     score_serial_save

/* The best-score display mirror is rebuilt from the first ranking and
 * the two active players. The four ranking arrays are contiguous. */
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        cmpi.w  #80,%d3
        bcs.s   .packed_score
        cmpi.w  #140,%d3
        bcs.s   .name_tile
        cmpi.w  #160,%d3
        bcs.s   .pilot
        cmpi.w  #7,%d0
        bls.s   .valid
        bra.s   .invalid
.pilot:
        cmpi.w  #3,%d0
        bls.s   .valid
        bra.s   .invalid
.name_tile:
        tst.w   %d0
        beq.s   .valid
        lea     SCORE_NAME_TILES,%a0
        moveq   #54,%d1
.next_tile:
        cmp.w   (%a0)+,%d0
        dbeq    %d1,.next_tile
        beq.s   .valid
        bra.s   .invalid
.packed_score:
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
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

score_gigawing_wait:
        jsr     0x0014c4
        move.w  %d0,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
