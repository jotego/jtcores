/* Shared Vampire Hunter 2 / Vampire Savior 2 native ranking record map.
 * D3 addresses the 224-word contiguous block: two 6x16-byte score tables
 * followed by 32 indexed 8-byte best records.
 */
        .equ    SCORE_RECORD_BASE,     64
        .equ    SCORE_RECORD_PAYLOAD,  67
        .equ    SCORE_RECORD_MARKER, 1023
        .equ    SCORE_RECORD_VALID, 0x4853
        .equ    SCORE_RECORD_HEADER, 0x0200+SCORE_PROFILE_ID

        .if SCORE_PAYLOAD_WORDS != 224
        .error "Vampire-family payload must be 224 words"
        .endif

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* Field layout matches the native 16-byte row and 8-byte indexed record.
 * D0 is preserved so both CRC passes cover the canonical payload word.
 */
score_record_validate:
        move.w  %d3,%d1
        cmpi.w  #96,%d1
        bcc.s   .vampire_index_word
        andi.w  #7,%d1
        cmpi.w  #2,%d1
        bcs     .vampire_bcd
        cmpi.w  #4,%d1
        bcs.s   .vampire_glyph_pair
        beq.s   .vampire_character
        cmpi.w  #5,%d1
        beq     .vampire_selector
        cmpi.w  #6,%d1
        beq     .vampire_count_selector
        tst.w   %d0
        beq     .vampire_valid
        bra     .vampire_invalid

.vampire_index_word:
        andi.w  #3,%d1
        cmpi.w  #2,%d1
        bcs     .vampire_bcd
.vampire_glyph_pair:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #45,%d1
        bhi     .vampire_invalid
        btst    #0,%d3
        bne.s   .vampire_fourth_glyph
        cmpi.b  #45,%d0
        bls     .vampire_valid
        bra     .vampire_invalid
.vampire_fourth_glyph:
        tst.b   %d0
        beq     .vampire_valid
        cmpi.b  #45,%d0
        beq     .vampire_valid
        bra     .vampire_invalid

.vampire_character:
        /* High byte is an index into a 32-entry actor table; low byte is
         * the rendered palette number. Keep both within their native bounds.
         */
        cmpi.b  #9,%d0
        bhi     .vampire_invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #0x12,%d1
        beq     .vampire_valid
        cmpi.w  #0x13,%d1
        beq     .vampire_valid
        cmpi.w  #0x10,%d1
        beq     .vampire_valid
        cmpi.w  #0x11,%d1
        beq     .vampire_valid
        cmpi.w  #0x18,%d1
        beq     .vampire_valid
        /* Secret actor 0x19 is stored in the main row unchanged.  The
         * native indexed-best helper aliases it to entry 0x18. */
        cmpi.w  #0x19,%d1
        beq     .vampire_valid
        cmpi.w  #0x0f,%d1
        bhi     .vampire_invalid
        cmpi.w  #0x0b,%d1
        bne.s   .vampire_valid
        bra.s   .vampire_invalid

.vampire_selector:
        cmpi.w  #0x01ff,%d0
        bhi     .vampire_invalid
        tst.b   %d0
        beq.s   .vampire_valid
        cmpi.b  #0xff,%d0
        beq.s   .vampire_valid
        bra.s   .vampire_invalid

.vampire_count_selector:
        cmpi.b  #1,%d0
        bhi     .vampire_invalid
        move.w  %d0,%d1
        andi.w  #0x0f00,%d1
        cmpi.w  #0x0900,%d1
        bhi     .vampire_invalid
        cmpi.w  #0x9901,%d0
        bls.s   .vampire_valid
        bra.s   .vampire_invalid

.vampire_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi     .vampire_invalid
        cmpi.w  #0x9090,%d1
        bhi     .vampire_invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .vampire_invalid
        cmpi.w  #0x0909,%d1
        bhi.s   .vampire_invalid
        btst    #0,%d3
        bne.s   .vampire_valid
        move.w  %d0,%d1
        andi.w  #0xf000,%d1
        bne.s   .vampire_invalid
.vampire_valid:
        moveq   #0,%d1
        rts
.vampire_invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
