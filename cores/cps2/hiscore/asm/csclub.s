/* Capcom Sports Club, Europe 971017. */
        .equ    SCORE_PROFILE_ID,       31
        .equ    SCORE_RAM,              0x00ff9894
        .equ    SCORE_PAYLOAD_WORDS,    150
        .equ    SCORE_EE_STOCK_FRAME,   0x027dda
        .equ    SCORE_EE_STOCK_CLOCK,   0x027e08
        .equ    SCORE_EE_STOCK_OUTPUT,  0x027e1a
        .equ    SCORE_EE_STOCK_WAIT,    0x027da4
        .equ    SCORE_EE_BUSY_OFFSET,   0x0c08
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xffbf
        .equ    SCORE_EE_DI_SET_MASK,   0x0010
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xffef

        .globl  csclub_defaults
csclub_defaults:
score_serial_defaults:
        dbra    %d6,.default_pointer
        bra     score_serial_restore
.default_pointer:
        jmp     0x033ade

/* One result task submits all four banks. D7 is free throughout the native
 * sorter. Its successful placement path marks even an equal-score insert. */
        .globl  csclub_finalize
csclub_finalize:
        move.l  %d7,-(%sp)
        moveq   #0,%d7
        jsr     0x03407a
        move.w  %sr,-(%sp)
        tst.b   %d7
        beq.s   .miss
        move.w  (%sp)+,%ccr
        movem.l (%sp)+,%d7
        jsr     score_serial_save
        jmp     0x004c0c
.miss:
        move.w  (%sp)+,%ccr
        movem.l (%sp)+,%d7
        jmp     0x004c0c

        .globl csclub_insert
csclub_insert:
        addq.w  #4,%d0
        move.l  %a2,0(%a1,%d0.w)
        moveq   #1,%d7
        jmp     0x034120

score_record_address:
        lea     SCORE_RAM,%a0
        adda.w  %d3,%a0
        adda.w  %d3,%a0
        rts

/* The first 80 bytes are ordered pointers. Each bank must contain all five
 * of its physical records exactly once. D7's upper bits hold the five used
 * slots; the shared DBRA loop uses only the low word. */
score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        cmpi.w  #40,%d1
        bcc.s   .rows
        btst    #0,%d1
        bne.s   .pointer_low
        cmpi.w  #0x00ff,%d0
        beq     .valid
        bra     .invalid
.pointer_low:
        divu.w  #10,%d1
        move.w  %d1,%d2
        swap    %d1
        cmpi.w  #1,%d1
        bne.s   .pointer_offset
        andi.l  #0xffff,%d7
.pointer_offset:
        mulu.w  #50,%d2
        moveq   #0,%d1
        move.w  %d0,%d1
        subi.w  #0x98e4,%d1
        sub.w   %d2,%d1
        cmpi.w  #150,%d2
        beq.s   .combined_pointer
        divu.w  #10,%d1
        bra.s   .check_slot
.combined_pointer:
        divu.w  #14,%d1
.check_slot:
        cmpi.w  #4,%d1
        bhi     .invalid
        swap    %d1
        tst.w   %d1
        bne     .invalid
        swap    %d1
        addi.w  #16,%d1
        bset    %d1,%d7
        bne     .invalid
        bra     .valid

/* The individual sport rows contain three name glyphs, a two-way emblem,
 * a binary score and a country/progress pair. Combined rows contain the
 * country/progress of all three sports after their total. */
.rows:
        subi.w  #40,%d1
        cmpi.w  #75,%d1
        bcc.s   .combined
        divu.w  #5,%d1
        swap    %d1
        cmpi.w  #4,%d1
        bne.s   .common
        moveq   #24,%d2
        cmpi.w  #65,%d3
        bcs.s   .country
        subq.w  #1,%d2
        cmpi.w  #90,%d3
        bcs.s   .country
        subq.w  #1,%d2
        bra.s   .country
.combined:
        subi.w  #75,%d1
        divu.w  #7,%d1
        swap    %d1
        cmpi.w  #4,%d1
        bcs.s   .common
        moveq   #28,%d2
        sub.w   %d1,%d2
.country:
        cmpi.b  #5,%d0
        bhi.s   .invalid
        cmpi.w  #0xff00,%d0
        beq.s   .valid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #22,%d1
        bcs.s   .valid
        cmp.w   %d2,%d1
        beq.s   .valid
        bra.s   .invalid
.common:
        tst.w   %d1
        beq.s   .two_glyphs
        cmpi.w  #1,%d1
        beq.s   .emblem
        cmpi.w  #3,%d1
        beq.s   .valid
        /* The native binary-to-decimal display consumes 27 bits. */
        cmpi.w  #0x07ff,%d0
        bls.s   .valid
        bra.s   .invalid
.two_glyphs:
        cmpi.b  #38,%d0
        bls.s   .upper_glyph
        cmpi.b  #42,%d0
        bne.s   .invalid
        bra.s   .upper_glyph
.emblem:
        cmpi.b  #1,%d0
        bhi.s   .invalid
.upper_glyph:
        cmpi.w  #0x26ff,%d0
        bls.s   .valid
        move.w  %d0,%d1
        andi.w  #0xff00,%d1
        cmpi.w  #0x2a00,%d1
        bne.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
