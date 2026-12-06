/* X-Men vs. Street Fighter, Europe 961004. */
        .equ    SCORE_PROFILE_ID,       10
        .equ    SCORE_RAM,              0x00ff256e
        .equ    SCORE_EE_STOCK_FRAME,   0x07a6c8
        .equ    SCORE_EE_STOCK_CLOCK,   0x07a6f0
        .equ    SCORE_EE_STOCK_OUTPUT,  0x07a6fa
        .equ    SCORE_EE_STOCK_WAIT,    score_versus_wait
        .equ    SCORE_VERSUS_STOCK_WAIT, 0x07a694
        .equ    SCORE_EE_BUSY_OFFSET,   0x7ba5
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_VERSUS_EVEN_CHARACTER, 36
        .equ    SCORE_VERSUS_OPAQUE_FLAGS, 1

/* The two default copies share the original initializer tail. */
        .globl  xmvsf_restore_entry
xmvsf_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

score_serial_defaults:
        lea     0x0007755e,%a0
        lea     -0x5a92(%a5),%a1
        jsr     0x00076f36
        rts

/* The native completion path has considered both banks and their initials. */
        .globl  xmvsf_completion_entry
xmvsf_completion_entry:
        andi.b  #0xfe,%ccr
        bsr     score_serial_save
        rts

        .include "cores/cps2/hiscore/asm/score-serial-versus.inc"
        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
