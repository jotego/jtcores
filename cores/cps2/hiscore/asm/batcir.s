/* Battle Circuit, Europe 970319. */
        .equ    SCORE_PROFILE_ID,       27
        .equ    SCORE_RAM,              0x00ff0482
        .equ    SCORE_PAYLOAD_WORDS,    140
        .equ    SCORE_EE_STOCK_FRAME,   0x00014128
        .equ    SCORE_EE_STOCK_CLOCK,   0x00014156
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00014168
        .equ    SCORE_EE_STOCK_WAIT,    0x000140f2
        .equ    SCORE_EE_BUSY_OFFSET,   -0x273f
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xffbf
        .equ    SCORE_EE_DI_SET_MASK,   0x0010
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xffef

/* Preserve the native 20-row copy loop, then restore at its exit. */
        .globl  batcir_restore_exit
batcir_restore_exit:
score_serial_defaults:
        dbra    %d0,.another_default_row
        bra     score_serial_restore
.another_default_row:
        jmp     0x000206bc

/* The stock insertion path has shifted the table, copied the initials,
 * score, seat and stage, and filled the final two metadata bytes by here. */
        .globl  batcir_completion_exit
batcir_completion_exit:
        tst.b   %a5@(-0x26a6)
        beq.s   .finish_native_row
        cmpi.b  #7,%a5@(-0x26cc)
        bne.s   .finish_native_row
        move.b  #1,(%a1)
.finish_native_row:
        jsr     0x00020284
        bra     score_serial_save

/* Twenty 14-byte native rows: three character IDs, eight BCD score digits,
 * player/stage metadata, placement, and a one-bit native flag. */
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #7,%d1
        swap    %d1
        cmpi.w  #3,%d1
        bcs.s   .name_id
        cmpi.w  #5,%d1
        bcs.s   .score_bcd
        beq.s   .player_stage
        bra.s   .rank_flag

.name_id:
        /* The native renderer indexes a 40-word character tile table. */
        cmpi.w  #39,%d0
        bls.s   .valid
        bra.s   .invalid

.score_bcd:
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

.player_stage:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #4,%d1
        bhi.s   .invalid
        cmpi.b  #7,%d0
        bhi.s   .invalid
        bra.s   .valid

.rank_flag:
        cmpi.b  #1,%d0
        bhi.s   .invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #20,%d1
        bhi.s   .invalid
        cmpi.w  #20,%d1
        bne.s   .valid
        cmpi.b  #1,%d0
        bne.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
