/* Dungeons & Dragons: Shadow over Mystara, Europe 960619. */
        .equ    SCORE_PROFILE_ID,       32
        .equ    SCORE_RAM,              0x00ff0fd0
        .equ    SCORE_PAYLOAD_WORDS,    70
        .equ    SCORE_EE_STOCK_FRAME,   0x02d9f4
        .equ    SCORE_EE_STOCK_CLOCK,   0x02da22
        .equ    SCORE_EE_STOCK_OUTPUT,  0x02da2c
        .equ    SCORE_EE_STOCK_WAIT,    ddsom_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x0074
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .globl  ddsom_defaults
ddsom_defaults:
score_serial_defaults:
        dbra    %d6,.next_default
        bra     score_serial_restore
.next_default:
        jmp     0x01809c

/* A0 is the completed player. All four callers submit an already named
 * character. The native sorter rejects a low score before this store. */
        .globl  ddsom_insert
ddsom_insert:
        move.b  3(%a0),1(%a1)
        jsr     0x0180e4
        bra     score_serial_save

ddsom_wait:
        jsr     0x02d9c0
        move.w  %d0,%d1
        rts

score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #7,%d1
        move.w  %d1,%d2
        swap    %d1
        tst.w   %d1
        beq     .level_class
        cmpi.w  #4,%d1
        bcs.s   .name
        beq.s   .score_high
        cmpi.w  #5,%d1
        beq.s   .score_bcd
        /* The sorter leaves the zero-based physical row ordinal in place.
         * The other byte is the completed-game flag from player +$193. */
        cmpi.b  #1,%d0
        bhi     .invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmp.w   %d2,%d1
        beq     .valid
        bra     .invalid
.score_high:
        cmpi.w  #0x0999,%d0
        bhi     .invalid
.score_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi     .invalid
        cmpi.w  #0x9090,%d1
        bhi     .invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi     .invalid
        cmpi.w  #0x0909,%d1
        bls     .valid
        bra     .invalid

.name:
        /* Two keyboard palettes, kana modifiers and the native $FF pad.
         * Expanded class names have six consecutive, position-specific
         * glyphs. Rank ten can hold the unexpanded first-byte selector. */
        add.w   %d1,%d1
        subq.w  #2,%d1
        move.w  %d1,%d2
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .glyph
        bne.s   .invalid
        addq.w  #1,%d2
        moveq   #0,%d1
        move.b  %d0,%d1
.glyph:
        cmpi.b  #0x6a,%d1
        bls.s   .valid
        cmpi.b  #0x81,%d1
        bhi.s   .expanded
        cmpi.b  #0x6b,%d1
        beq.s   .invalid
        cmpi.b  #0x70,%d1
        bcs.s   .valid
        cmpi.b  #0x71,%d1
        bls.s   .invalid
        cmpi.b  #0x75,%d1
        bcs.s   .valid
        cmpi.b  #0x76,%d1
        bls.s   .invalid
        bra.s   .valid
.expanded:
        cmpi.b  #0xff,%d1
        beq.s   .valid
        cmpi.w  #64,%d3
        bne.s   .rendered
        tst.w   %d2
        bne.s   .rendered
        cmpi.b  #0xf9,%d1
        bcc.s   .valid
.rendered:
        sub.w   %d2,%d1
        cmpi.w  #0x82,%d1
        beq.s   .valid
        subi.w  #0x88,%d1
        cmpi.w  #0x20,%d1
        bhi.s   .invalid
        andi.w  #7,%d1
        beq.s   .valid
        bra.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

.level_class:
        /* Low/high native level for each class pair, from character setup
         * at $16B20 and the level-up clamp at $CE74C. */
        cmpi.b  #11,%d0
        bhi.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x000e,%d1
        move.w  #0x0c15,%d2
        tst.w   %d1
        beq.s   .level_range
        move.w  #0x0c16,%d2
        cmpi.w  #2,%d1
        beq.s   .level_range
        move.w  #0x080a,%d2
        cmpi.w  #4,%d1
        beq.s   .level_range
        move.w  #0x0a0c,%d2
        cmpi.w  #6,%d1
        beq.s   .level_range
        move.w  #0x0e15,%d2
        cmpi.w  #8,%d1
        beq.s   .level_range
        move.w  #0x0b17,%d2
.level_range:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmp.b   %d2,%d1
        bhi.s   .invalid
        lsr.w   #8,%d2
        cmp.b   %d2,%d1
        bcs.s   .invalid
        bra.s   .valid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
