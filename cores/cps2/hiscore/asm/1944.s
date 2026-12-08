/* 1944: The Loop Master, Europe 000620. */
        .equ    SCORE_PROFILE_ID,       36
        .equ    SCORE_RAM,              0x00921d90
        .equ    SCORE_PAYLOAD_WORDS,    92
        .equ    SCORE_EE_STOCK_FRAME,   0x05306e
        /* The native clock entry starts with the CPS2 watchdog compare. */
        .equ    SCORE_EE_STOCK_CLOCK,   0x053096
        .equ    SCORE_EE_STOCK_OUTPUT,  0x0530a6
        .equ    SCORE_EE_BUSY_ADDRESS,  0x0092d057
        .equ    SCORE_EE_BUSY_BYTE,     1
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .set    SCORE_EE_STOCK_WAIT,    score_1944_wait

/* Last factory glyph and the original initializer's return. */
        .globl  _1944_restore_exit
_1944_restore_exit:
score_serial_defaults:
        move.w  #0x8018,(%a0)+
        bra     score_serial_restore

/* The native qualifier calls the ranking writer only for a new entry.
 * Replay its final initials loop and save once after the third glyph. */
        .globl  _1944_completion_exit
_1944_completion_exit:
        move.w  %d0,(%a0)+
        dbra    %d1,.more_initials
        bra     score_serial_save
.more_initials:
        jmp     0x005894

/* A running best followed by ten scores, two parallel metadata arrays,
 * and ten triples of 16-bit glyphs, in the original VRAM layout. */
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

score_record_validate:
        cmpi.w  #22,%d3
        bcs.s   .packed_score
        cmpi.w  #42,%d3
        bcs.s   .stage_metadata
        cmpi.w  #62,%d3
        bcs.s   .percentage_digits
        move.w  %d0,%d1
        andi.w  #0x7fff,%d1
        cmpi.w  #0x44,%d1
        bls.s   .valid
        bra.s   .invalid
.packed_score:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.w  #0x9090,%d1
        bhi.s   .invalid
        cmpi.b  #0x90,%d1
        bhi.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        bra.s   .check_digits
.stage_metadata:
        btst    #0,%d3
        bne.s   .valid
        /* The native renderer uses the first byte as a 15-entry index. */
        cmpi.w  #0x0eff,%d0
        bls.s   .valid
        bra.s   .invalid
.percentage_digits:
        move.w  %d0,%d1
.check_digits:
        cmpi.w  #0x0909,%d1
        bhi.s   .invalid
        cmpi.b  #9,%d1
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

/* Follow the stock pulse sequence and bound without invoking its machine
 * recovery path. Both exits leave CS low and report readiness in D1. */
score_1944_wait:
        ori.w   #0x4000,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        move.l  #0x2ffff,%d1
.wait_clock:
        subq.l  #1,%d1
        beq.s   .wait_release
        jsr     SCORE_EE_STOCK_CLOCK
        move.w  0x00804020,%d0
        btst    #0,%d0
        beq.s   .wait_clock
.wait_release:
        andi.w  #0xbfff,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        jsr     SCORE_EE_STOCK_CLOCK
        tst.l   %d1
        seq     %d1
        andi.w  #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
