/* Vampire Savior: The Lord of Vampire, Europe 970519. */
        .equ    SCORE_PROFILE_ID,       19
        .equ    SCORE_RAM,              0x00fff426
        .equ    SCORE_PAYLOAD_WORDS,    160
        .equ    SCORE_EE_STOCK_FRAME,   0x000022fa
        .equ    SCORE_EE_STOCK_CLOCK,   0x00002328
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00002332
        .equ    SCORE_EE_STOCK_WAIT,    score_vsav_wait
        .equ    SCORE_VERSUS_STOCK_WAIT, 0x000022c6
        .equ    SCORE_EE_BUSY_OFFSET,   0x0087
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* Boot calls the stock native initializer before entering the main loop. */
        .globl  vsav_restore_entry
vsav_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        jmp     0x000010cc

        .globl  score_serial_defaults
score_serial_defaults:
        jmp     0x0002180a

/* $1495A is reached after both native initials writes. Reproduce the
 * conditional indexed-best update before committing the full 320-byte image.
 */
        .globl  vsav_completion_entry
vsav_completion_entry:
        tst.b   0x03c0(%fp)
        beq.s   .vsav_check_peer
        jsr     0x00014a8e
.vsav_check_peer:
        /* The native peer may still be editing a provisional ranking row. */
        move.w  %sr,-(%sp)
        move.l  %a0,-(%sp)
        lea     0x0800(%a5),%a0
        tst.b   0x0381(%fp)
        beq.s   .vsav_peer_state
        lea     0x0400(%a5),%a0
.vsav_peer_state:
        tst.b   0x0380(%a0)
        bne.s   .vsav_save
        cmpi.w  #0x0802,0x0384(%a0)
        beq.s   .vsav_defer
.vsav_save:
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        bra     score_serial_save
.vsav_defer:
        movea.l (%sp)+,%a0
        move.w  (%sp)+,%ccr
        rts

/* The stock wait routine reports success in D0 instead of D1. */
score_vsav_wait:
        jsr     SCORE_VERSUS_STOCK_WAIT
        move.w  %d0,%d1
        rts

/* Payload word mapping is the contiguous native block FFF426–FFF565:
 * 96 words for two six-row tables and 64 words for sixteen indexed entries.
 */
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* Main rows contain scores, glyphs and eight metadata bytes. Indexed
 * rows have only their score and glyphs. */
score_record_validate:
        move.w  %d3,%d1
        cmpi.w  #96,%d1
        bcc.s   .vsav_index_word
        andi.w  #7,%d1
        cmpi.w  #2,%d1
        bcs     .vsav_bcd
        cmpi.w  #4,%d1
        bcs.s   .vsav_glyph_pair
        beq.s   .vsav_character_byte
        cmpi.w  #5,%d1
        beq.s   .vsav_selector_flag
        cmpi.w  #6,%d1
        beq     .vsav_count_selector
        tst.w   %d0
        beq     .vsav_valid
        bra     .vsav_invalid
.vsav_index_word:
        andi.w  #3,%d1
        cmpi.w  #2,%d1
        bcs     .vsav_bcd
.vsav_glyph_pair:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #45,%d1
        bhi     .vsav_invalid
        btst    #0,%d3
        bne.s   .vsav_fourth_glyph
        cmpi.b  #45,%d0
        bls     .vsav_valid
        bra     .vsav_invalid
.vsav_fourth_glyph:
        tst.b   %d0
        beq     .vsav_valid
        cmpi.b  #45,%d0
        beq     .vsav_valid
        bra     .vsav_invalid
.vsav_character_byte:
        /* Normal characters except Random, plus alternate and boss IDs. */
        cmpi.b  #9,%d0
        bhi     .vsav_invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #0x12,%d1
        beq     .vsav_valid
        cmpi.w  #0x18,%d1
        beq     .vsav_valid
        cmpi.w  #0x0f,%d1
        bhi     .vsav_invalid
        cmpi.w  #0x0b,%d1
        bne     .vsav_valid
        bra     .vsav_invalid
.vsav_selector_flag:
        cmpi.w  #0x01ff,%d0
        bhi     .vsav_invalid
        tst.b   %d0
        beq     .vsav_valid
        cmpi.b  #0xff,%d0
        beq     .vsav_valid
        bra     .vsav_invalid
.vsav_count_selector:
        cmpi.b  #1,%d0
        bhi     .vsav_invalid
        move.w  %d0,%d1
        andi.w  #0x0f00,%d1
        cmpi.w  #0x0900,%d1
        bhi     .vsav_invalid
        cmpi.w  #0x9901,%d0
        bls     .vsav_valid
        bra     .vsav_invalid
.vsav_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi     .vsav_invalid
        cmpi.w  #0x9090,%d1
        bhi     .vsav_invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .vsav_invalid
        cmpi.w  #0x0909,%d1
        bhi.s   .vsav_invalid
.vsav_check_score_top:
        btst    #0,%d3
        bne.s   .vsav_valid
        move.w  %d0,%d1
        andi.w  #0xf000,%d1
        bne.s   .vsav_invalid
.vsav_valid:
        moveq   #0,%d1
        rts
.vsav_invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
