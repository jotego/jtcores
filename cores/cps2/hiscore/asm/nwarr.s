/* Night Warriors: Darkstalkers' Revenge, exact stock set nwarr. */
        .equ    SCORE_PROFILE,       7
        .equ    SCORE_PROFILE_ID,    SCORE_PROFILE
        .equ    SCORE_RAM,           0x00fff4ea
        .equ    SCORE_AUX_RAM,       0x00ffe9b6
        .equ    SCORE_PAYLOAD_WORDS, 36
        .equ    SCORE_EE_STOCK_FRAME,  0x000201ac
        .equ    SCORE_EE_STOCK_CLOCK,  0x000201da
        .equ    SCORE_EE_STOCK_OUTPUT, 0x000201ec
        .equ    SCORE_EE_STOCK_WAIT,   0x00020176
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

/* $00075A follows the complete five-row copy and native setup call. */
        .globl  nwarr_restore_entry
nwarr_restore_entry:
        bsr     score_serial_restore
        move.b  #1,0x0262(%a5)
        jmp     0x00000760

/* $027908 sorts the candidate, then updates the full first-row mirror. */
        .globl  nwarr_insert_entry
nwarr_insert_entry:
        move.l  #0x20202020,0x049a(%a6)
        bsr     score_serial_save
        rts
