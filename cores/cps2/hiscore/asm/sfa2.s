/* Street Fighter Alpha 2, Europe 960229. */
        .equ    SCORE_EE_STOCK_FRAME,  0xb694
        .equ    SCORE_EE_STOCK_CLOCK,  0xb6c2
        .equ    SCORE_EE_STOCK_OUTPUT, 0xb6cc
        .equ    SCORE_EE_STOCK_WAIT,   alpha2_wait
        .equ    SCORE_EE_BUSY_OFFSET,  0x87
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .equ    SCORE_PROFILE_ID,       13
        .equ    ALPHA2_TABLE1,          0x00ffdf6a
        .equ    ALPHA2_TABLE2,          0x00ffdfca
        .equ    ALPHA2_TABLE_BYTES,     80
        .equ    ALPHA2_CHARACTER_MAX,   20
        .equ    ALPHA2_PAYLOAD_BYTES,   226

/* $C97A installs the first default table. Replay both LEAs and continue at
 * the native copy loop, which initializes both tables and the mode flags. */
        .globl  sfa2_restore_entry
sfa2_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

score_serial_defaults:
        lea     0x0000c9d6.l,%a0
        lea     0x5f6a(%a5),%a1
        jsr     0x0000c982
        rts

/* Update the independent second ranking when it qualified. Save the first
 * table even when there is no second-table entry. */
        .globl  sfa2_completion_entry
sfa2_completion_entry:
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
        jsr     0xb660
        move.w  %d0,%d1
        rts

        .include "cores/cps2/hiscore/asm/alpha2-serial.inc"
        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
