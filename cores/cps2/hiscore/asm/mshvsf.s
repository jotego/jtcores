/* Marvel Super Heroes vs. Street Fighter, Europe 970625. */
        .equ    SCORE_PROFILE_ID,       8
        .equ    SCORE_RAM,              0x00ff2b0c
        .equ    SCORE_EE_STOCK_FRAME,   0x0ae172
        .equ    SCORE_EE_STOCK_CLOCK,   0x0ae19a
        .equ    SCORE_EE_STOCK_OUTPUT,  0x0ae1a4
        .equ    SCORE_EE_STOCK_WAIT,    score_versus_wait
        .equ    SCORE_VERSUS_STOCK_WAIT, 0x0ae13e
        .equ    SCORE_EE_BUSY_OFFSET,   0x7cc1
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* Replay the two displaced LEAs, then run the native defaults copy. */
        .globl  mshvsf_restore_entry
mshvsf_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

score_serial_defaults:
        lea     0x000aa874,%a0
        lea     -0x54f4(%a5),%a1
        jsr     0x000aa220
        rts

/* The dispatcher has already considered both ranking banks. */
        .globl  mshvsf_completion_entry
mshvsf_completion_entry:
        andi.b  #0xfe,%ccr
        bsr     score_serial_save
        rts

        .include "cores/cps2/hiscore/asm/score-serial-versus.inc"
        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
