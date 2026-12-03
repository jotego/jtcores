/* Dungeons & Dragons: Tower of Doom, Europe 940412. */
        .equ    SCORE_PROFILE_ID,       33
        .equ    SCORE_RAM,              0x00ff1050
        .equ    SCORE_PAYLOAD_WORDS,    240
        .equ    SCORE_EE_STOCK_FRAME,   0x0016f8
        .equ    SCORE_EE_STOCK_CLOCK,   0x00172c
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00173e
        .equ    SCORE_EE_STOCK_WAIT,    0x0016bc
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        /* The native settings transaction runs during startup and service.
         * The game has no competing frame writer or busy flag. */
        .equ    SCORE_EE_NO_BUSY,       1
        .equ    SCORE_RECORD_RESTORE_MAP, 1

        .globl  ddtod_defaults
ddtod_defaults:
score_serial_defaults:
        dbra    %d0,.next_default
        bra     score_serial_restore
.next_default:
        jmp     0x0362d2

/* $36514 sorts the thirty displayed rows and three extra candidate slots.
 * The fourth spare slot participates only in the final, undisplayed swap.
 * A score equal to the current cutoff wins the native tie comparison. */
        .globl  ddtod_sort
ddtod_sort:
        lea     -0x6fb0(%a5),%a1
        lea     -0x6db0(%a5),%a2
        move.l  474(%a1),%d0
        cmp.l   490(%a1),%d0
        bls.s   .retained
        cmp.l   506(%a1),%d0
        bls.s   .retained
        cmp.l   522(%a1),%d0
        bls.s   .retained
        jmp     0x03651c
.retained:
        jsr     0x03651c
        bra     score_serial_save

/* The low flag of the last word marks an entry as new for one display.
 * Leave the native crown byte intact when clearing that first-show flag. */
score_record_restore_address:
        move.w  %d3,%d1
        andi.w  #7,%d1
        cmpi.w  #7,%d1
        bne.s   score_record_address
        andi.w  #0xff00,%d0
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        move.w  %d3,%d1
        andi.w  #7,%d1
        beq.s   .level_class
        cmpi.w  #5,%d1
        bcs.s   .glyph_pair
        beq.s   .high_score
        cmpi.w  #7,%d1
        bne.s   .decimal
        /* Actor +$9F copies the occupied flag at the ending. The sorter's
         * +15 is set to one on entry and consumed by the ranking display. */
        cmpi.b  #1,%d0
        bhi.s   .invalid
        cmpi.w  #0x0101,%d0
        bls.s   .valid
        bra.s   .invalid
.level_class:
        cmpi.b  #3,%d0
        bhi.s   .invalid
        cmpi.w  #0x0100,%d0
        bcs.s   .invalid
        cmpi.w  #0x0d02,%d0
        bls.s   .valid
        bra.s   .invalid
.glyph_pair:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.b  #0x2e,%d1
        bls.s   .low_glyph
        cmpi.b  #0xff,%d1
        bne.s   .invalid
.low_glyph:
        cmpi.b  #0x2e,%d0
        bls.s   .valid
        cmpi.b  #0xff,%d0
        beq.s   .valid
        bra.s   .invalid
.high_score:
        cmpi.w  #0x0999,%d0
        bhi.s   .invalid
.decimal:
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
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
