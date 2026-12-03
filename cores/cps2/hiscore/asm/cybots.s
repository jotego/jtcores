/* Cyberbots: Fullmetal Madness, Europe 950424. */
        .equ    SCORE_PROFILE_ID,       23
        .equ    SCORE_RAM,              0x00ffe6a0
        .equ    SCORE_PAYLOAD_WORDS,    40
        .equ    SCORE_EE_STOCK_FRAME,   0x00961e
        .equ    SCORE_EE_STOCK_CLOCK,   0x00964c
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00965e
        .equ    SCORE_EE_STOCK_WAIT,    0x0095e8
        .equ    SCORE_EE_BUSY_OFFSET,   0x00e0
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xffbf
        .equ    SCORE_EE_DI_SET_MASK,   0x0010
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xffef

/* Replay the final three native copies before restoring the rows. */
        .globl  cybots_restore_entry
cybots_restore_entry:
score_serial_defaults:
        move.l  (%a1)+,(%a0)+
        move.l  (%a1)+,(%a0)+
        move.l  (%a1)+,(%a0)+
        bsr     score_serial_restore
        jmp     0x0004f2

/* Complete the last stock row store before validating and saving. */
        .globl  cybots_completion_entry
cybots_completion_entry:
        move.b  0x038c(%a6),0x0b(%a0,%d0.w)
        bsr     score_serial_save
        jmp     0x004f9a

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        move.w  %d3,%d1
        andi.w  #7,%d1
        beq.s   .score_high
        subq.w  #1,%d1
        beq.s   .packed_score
        subq.w  #1,%d1
        beq.s   .two_glyphs
        subq.w  #1,%d1
        beq.s   .glyph_pad
        subq.w  #1,%d1
        beq.s   .wins_and_combo
        subq.w  #1,%d1
        beq     .pilot_mech
        tst.w   %d0
        beq.s   .valid
        bra.s   .invalid
.score_high:
        cmpi.w  #0x0999,%d0
        bhi.s   .invalid
.packed_score:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .invalid
        cmpi.w  #0x9090,%d1
        bhi.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .invalid
        cmpi.w  #0x0909,%d1
        bls.s   .valid
.invalid:
        moveq   #1,%d1
        rts
.valid:
        moveq   #0,%d1
        rts
.two_glyphs:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .glyph
        bne.s   .invalid
        move.b  %d0,%d1
        bra.s   .glyph
.glyph_pad:
        cmpi.b  #0x20,%d0
        bne.s   .invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
.glyph:
        cmpi.b  #0x20,%d1
        beq.s   .valid
        cmpi.b  #0x2c,%d1
        bcs.s   .invalid
        cmpi.b  #0x2e,%d1
        bls.s   .valid
        cmpi.b  #0x41,%d1
        bcs.s   .invalid
        cmpi.b  #0x5a,%d1
        bls.s   .valid
        bra.s   .invalid
.wins_and_combo:
        /* The native combo statistic remains zero until a two-hit combo. */
        cmpi.b  #1,%d0
        beq.s   .invalid
        bra.s   .packed_score
.pilot_mech:
        cmpi.b  #15,%d0
        bhi.s   .invalid
        cmpi.w  #0x050f,%d0
        bls.s   .valid
        bra.s   .invalid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
