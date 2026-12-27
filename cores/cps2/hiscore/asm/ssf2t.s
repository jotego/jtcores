/* Super Street Fighter II Turbo, exact stock set ssf2t. */
        .equ    SCORE_PROFILE, 1
        .equ    SCORE_RAM, 0x00ffd6a2
        .equ    SCORE_BEST_RAM, 0x00ffd71a
        .equ    SCORE_EE_STOCK_FRAME,  0x000088c8
        .equ    SCORE_EE_STOCK_CLOCK,  0x000088f6
        .equ    SCORE_EE_STOCK_OUTPUT, 0x00008908
        .equ    SCORE_EE_STOCK_WAIT,   0x00008892
        .equ    SCORE_EE_BUSY_OFFSET,  0x0354
        .globl  score_serial_defaults
score_serial_defaults:
        lea     0x56a2(%a5),%a0
        lea     0x50(%a0),%a1
        jmp     0x000002ce
        .include "cores/cps2/hiscore/asm/score-serial-image.inc"

/* Set up the two related destination pointers for the native initializer. */
        .globl  ssf2t_restore_entry
ssf2t_restore_entry:
        bsr     score_serial_defaults
        bsr     score_restore
        rts

/* $9900 is reached by branches as well as a subroutine call. Run the stock
 * insertion body and tail here, then return to the original caller. */
        .globl  ssf2t_insert_entry
ssf2t_insert_entry:
        jsr     0x00009b88
        bsr     score_save
        jmp     0x0000986e
