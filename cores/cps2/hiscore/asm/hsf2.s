/* Hyper Street Fighter II, exact stock set hsf2, serial EEPROM backend. */
        .equ    SCORE_PROFILE, 2
        .equ    SCORE_RAM, 0x00ffd454
        .equ    SCORE_BEST_RAM, 0x00ffd4cc
        .equ    SCORE_EE_BUSY_OFFSET, 0x02ec
        .equ    SCORE_EE_STOCK_FRAME, 0x00007c3e
        .equ    SCORE_EE_STOCK_CLOCK, 0x00007c6c
        .equ    SCORE_EE_STOCK_OUTPUT, 0x00007c7e
        .equ    SCORE_EE_STOCK_WAIT, 0x00007c08
        .include "cores/cps2/hiscore/asm/score-serial-image.inc"

/* Set the template and destination pointers for the native initializer. */
        .globl  score_serial_defaults
score_serial_defaults:
        lea     0x5454(%a5),%a0
        movea.l #0x12fc,%a1
        jmp     0x000012e6

/* Restore after the native initializer has filled the tables. */
        .globl  hsf2_restore_entry
hsf2_restore_entry:
        bsr     score_serial_defaults
        bsr     score_restore
        rts

/* Preserve the native candidate write and sort tail before saving. */
        .globl  hsf2_insert_entry
hsf2_insert_entry:
        move.l  0x031c(%a6),0x547c(%a5)
        jsr     0x00008e50
        bsr     score_save
        rts
