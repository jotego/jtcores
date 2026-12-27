/* Street Fighter Zero 2 Alpha, Asia 960826. */
        .equ    SCORE_EE_STOCK_FRAME,  0xc6ac
        .equ    SCORE_EE_STOCK_CLOCK,  0xc6da
        .equ    SCORE_EE_STOCK_OUTPUT, 0xc6e4
        .equ    SCORE_EE_STOCK_WAIT,   alpha2_wait
        .equ    SCORE_EE_BUSY_OFFSET,  0x87
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .equ    SCORE_PROFILE_ID,       14
        .equ    ALPHA2_TABLE1,          0x00ffdf6a
        .equ    ALPHA2_TABLE2,          0x00ffdfca
        .equ    ALPHA2_TABLE_BYTES,     80
        .equ    ALPHA2_CHARACTER_MAX,   31
        .equ    ALPHA2_PAYLOAD_BYTES,   226

/* $DA18 installs the first default table. Replay both LEAs and continue at
 * the native copy loop, which initializes both tables and the mode flags. */
        .globl  sfz2al_restore_entry
sfz2al_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

score_serial_defaults:
        lea     0x0000da74.l,%a0
        lea     0x5f6a(%a5),%a1
        jsr     0x0000da20
        rts

/* Update the independent second ranking when it qualified. Save the first
 * table even when there is no second-table entry. */
        .globl  sfz2al_completion_entry
sfz2al_completion_entry:
        moveq   #0,%d0
        move.b  0x00f9(%fp),%d0
        lea     0x5fba(%a5),%a0
        cmpi.b  #6,%d0
        bcc     .second_done
        lsl.w   #4,%d0
        move.l  0x00f4(%fp),4(%a0,%d0.w)
.second_done:
        bsr     score_serial_save
        rts

/* The native ready routine returns its status in D0. */
alpha2_wait:
        jsr     0xc678
        move.w  %d0,%d1
        rts

        .include "cores/cps2/hiscore/asm/alpha2-serial.inc"
        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
