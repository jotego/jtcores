/* Mega Man 2: The Power Fighters, USA 960708. */
        .equ    SCORE_PROFILE_ID,       30
        .equ    SCORE_RAM,              0x00ffefc0
        .equ    TIME_WORDS,             60
        .equ    SCORE_PAYLOAD_WORDS,    120
        .equ    SCORE_EE_STOCK_FRAME,   0x008c10
        .equ    SCORE_EE_STOCK_CLOCK,   0x008c3e
        .equ    SCORE_EE_STOCK_OUTPUT,  0x008c48
        .equ    SCORE_EE_STOCK_WAIT,    megaman2_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x00a7
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .globl  megaman2_defaults
megaman2_defaults:
score_serial_defaults:
        dbra    %d6,.default_row
        bra     score_serial_restore
.default_row:
        jmp     0x01c938

/* The two sorters each return the actual place in D6, or -1 on a miss.
 * The current player publishes the final initials only at these sorters.
 * The other editor still holds its pending name entirely inside its actor. */
        .globl  megaman2_finalize
megaman2_finalize:
        move.b  3(%a6),0xf3(%a6)
        jsr     0x01c282
        tst.b   %d6
        bpl.s   .time_ranked
        jsr     0x01c2da
        tst.b   %d6
        bmi.s   .miss
        bra.s   .save
.time_ranked:
        jsr     0x01c2da
.save:
        clr.b   0x9b(%a6)
        bra     score_serial_save
.miss:
        clr.b   0x9b(%a6)
        rts

megaman2_wait:
        jsr     0x008bdc
        move.w  %d0,%d1
        rts

/* Each route holds five eight-byte entries and an unused eight-byte slot. */
score_record_address:
        move.l  %d3,%d1
        divu.w  #20,%d1
        lsl.w   #3,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        adda.w  %d3,%a0
        adda.w  %d3,%a0
        rts

score_record_validate:
        move.w  %d3,%d1
        andi.w  #3,%d1
        cmpi.w  #2,%d1
        beq.s   .initials
        bhi.s   .character
        cmpi.w  #TIME_WORDS,%d3
        bcc     .score
        tst.w   %d1
        bne.s   .time_low
        cmpi.w  #0x0059,%d0
        bhi.s   .invalid
        bra     .bcd
.time_low:
        cmpi.w  #0x5998,%d0
        bhi.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x000f,%d1
        move.w  #0x016b,%d2
        btst    %d1,%d2
        beq.s   .invalid
        bra     .bcd
.initials:
        cmpi.b  #0x41,%d0
        bcs.s   .invalid
        cmpi.b  #0x68,%d0
        bhi.s   .invalid
        bra.s   .letter
.character:
        cmpi.b  #3,%d0
        bhi.s   .invalid
.letter:
        cmpi.w  #0x4100,%d0
        bcs.s   .invalid
        cmpi.w  #0x68ff,%d0
        bls.s   .valid
.invalid:
        moveq   #1,%d1
        rts
.valid:
        moveq   #0,%d1
        rts

/* Stage bonuses can cross the normal $09999900 award ceiling, since
 * $16ff8 tests the old score. At completion $68e8 adds the packed continue
 * count (00..99) as a binary integer. The low byte can therefore exceed
 * $99, with at most one carry into the hundreds byte. D7's high bit tracks
 * the top usable score word without disturbing the shared DBRA counter. */
.score:
        tst.w   %d1
        bne.s   .score_low
        bclr    #31,%d7
        cmpi.w  #0x1003,%d0
        bhi.s   .invalid
        bne.s   .bcd
        bset    #31,%d7
        bra.s   .bcd
.score_low:
        btst    #31,%d7
        beq.s   .hundreds
        cmpi.w  #0x9832,%d0
        bhi.s   .invalid
.hundreds:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.b  #0x9a,%d1
        bhi.s   .invalid
        andi.w  #0x000f,%d1
        cmpi.b  #9,%d1
        bls.s   .valid
        cmpi.b  #10,%d1
        bne.s   .invalid
        cmpi.b  #0x32,%d0
        bls.s   .valid
        bra.s   .invalid
.bcd:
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
        bra.s   .invalid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
