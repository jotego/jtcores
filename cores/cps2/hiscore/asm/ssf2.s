/* Super Street Fighter II, exact stock set ssf2, serial EEPROM backend. */
        .equ    SCORE_PROFILE, 3
        .equ    SCORE_RAM, 0x00ffd5a2
        .equ    SCORE_BEST_RAM, 0x00ffd61a
        .equ    SCORE_EE_BUSY_OFFSET, 0x0354
        .equ    SCORE_EE_STOCK_FRAME, 0x00007d82
        .equ    SCORE_EE_STOCK_CLOCK, 0x00007db0
        .equ    SCORE_EE_STOCK_OUTPUT, 0x00007dc2
        .equ    SCORE_EE_STOCK_WAIT, 0x00007d4c
        .include "cores/cps2/hiscore/asm/score-serial-image.inc"

/* Use the native initializer for the two related ranking destinations. */
        .globl  score_serial_defaults
score_serial_defaults:
        lea     0x55a2(%a5),%a0
        lea     0x50(%a0),%a1
        jmp     0x00000288

/* Restore after the native initializer has filled the two tables. */
        .globl  ssf2_restore_entry
ssf2_restore_entry:
        bsr     score_serial_defaults
        bsr     score_restore
        rts

/* Run stock insertion and its cleanup, save the sorted table, then return. */
        .globl  ssf2_insert_entry
ssf2_insert_entry:
        jsr     0x00008e76
        bsr     score_save
        clr.l   0x039a(%a6)
        jmp     0x00008c02
