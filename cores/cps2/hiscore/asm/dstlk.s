/* Darkstalkers: The Night Warriors, exact stock set dstlk. */
        .equ    SCORE_PROFILE,       6
        .equ    SCORE_PROFILE_ID,    SCORE_PROFILE
        .equ    SCORE_RAM,           0x00fff4aa
        .equ    SCORE_AUX_RAM,       0x00ffe976
        .equ    SCORE_PAYLOAD_WORDS, 36
        .equ    SCORE_EE_STOCK_FRAME,  0x0002b01a
        .equ    SCORE_EE_STOCK_CLOCK,  0x0002b048
        .equ    SCORE_EE_STOCK_OUTPUT, 0x0002b05a
        .equ    SCORE_EE_STOCK_WAIT,   0x0002afe4
        .equ    SCORE_EE_BUSY_OFFSET,  0x025c
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xffbf
        .equ    SCORE_EE_DI_SET_MASK,   0x0010
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xffef

        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"

        .include "cores/cps2/hiscore/asm/score-serial-dark-family.inc"
        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .globl  score_serial_defaults
        .set    score_serial_defaults, score_serial_restore

/* $000702 follows the complete five-row copy and its display setup. */
        .globl  dstlk_restore_entry
 dstlk_restore_entry:
        bsr     score_serial_restore
        move.b  #1,0x0262(%a5)
        jmp     0x0000070e

/* $03280A qualifies, inserts, sorts and refreshes the 12-byte display mirror. */
        .globl  dstlk_insert_entry
dstlk_insert_entry:
        move.l  #0x20202020,0x039a(%a6)
        bsr     score_serial_save
        rts
