/* Marvel vs. Capcom: Clash of Super Heroes, Europe 980123. */
        .equ    SCORE_PROFILE_ID,       9
        .equ    SCORE_RAM,              0x00ff26fe
        .equ    SCORE_EE_STOCK_FRAME,   0x0086de
        .equ    SCORE_EE_STOCK_CLOCK,   0x008706
        .equ    SCORE_EE_STOCK_OUTPUT,  0x008710
        .equ    SCORE_EE_STOCK_WAIT,    score_versus_wait
        .equ    SCORE_VERSUS_STOCK_WAIT, 0x0086aa
        .equ    SCORE_EE_BUSY_OFFSET,   0x7749
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_VERSUS_TWO_PORTRAITS, 1

/* Replay the two displaced LEAs, then run the native defaults copy. */
        .globl  mvsc_restore_entry
mvsc_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

score_serial_defaults:
        lea     0x000d36f8,%a0
        lea     -0x5902(%a5),%a1
        jsr     0x000d309e
        rts

/* The dispatcher has already considered both ranking banks and portraits. */
        .globl  mvsc_completion_entry
mvsc_completion_entry:
        andi.b  #0xfe,%ccr
        bsr     score_serial_save
        rts

        .include "cores/cps2/hiscore/asm/score-serial-versus.inc"
        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
