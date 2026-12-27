/* Alien vs. Predator, Europe 940520. */
        .equ    SCORE_PROFILE_ID,       34
        .equ    SCORE_PAYLOAD_WORDS,    300
        .equ    SCORE_EE_STOCK_FRAME,   0x000043d2
        .equ    SCORE_EE_STOCK_CLOCK,   0x00004400
        .equ    SCORE_EE_STOCK_OUTPUT,  0x0000440e
        .equ    SCORE_EE_STOCK_WAIT,    0x0000439e
        .equ    SCORE_EE_BUSY_OFFSET,   0x01df
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* The default copy loop and the alternate 10+40-row path converge at $19012.
 * Replace its DBF/RTS with the equivalent DBF decision and restore after the
 * last copied row. The DBF must not disturb the native condition codes. */
        .globl  score_serial_defaults
score_serial_defaults:
        move.w  %sr,-(%sp)
        subq.w  #1,%d6
        bmi   .defaults_done
        move.w  (%sp)+,%ccr
        jmp     0x0001900a
.defaults_done:
        move.w  (%sp)+,%ccr
        jmp     score_serial_restore

/* The only call to the native name writer at $F642 comes from the true
 * submission path at $F67E. Replay its final character write, then wait to
 * save until no other player seat is still in the initials editor. */
        .globl  avsp_name_complete
avsp_name_complete:
        jsr     0x0000f672
        move.b  %d1,(%a2)
        move.w  %sr,-(%sp)
        movem.l %d0-%d2/%a0,-(%sp)
        moveq   #0,%d0
        move.b  0x00d1(%a6),%d0
        moveq   #0,%d2
        lea     0x0380(%a5),%a0
.avsp_peer_scan:
        cmp.b   %d2,%d0
        beq.s   .avsp_next_seat
        cmpi.b  #8,0x00d4(%a0)
        bne.s   .avsp_next_seat
        tst.b   0x00d5(%a0)
        beq.s   .avsp_next_seat
        cmpi.b  #50,0x00eb(%a0)
        bcc.s   .avsp_next_seat
        bra.s   .avsp_restore_state
.avsp_next_seat:
        addq.w  #1,%d2
        lea     0x0100(%a0),%a0
        cmpi.w  #3,%d2
        bcs.s   .avsp_peer_scan
        bsr     score_serial_save
 .avsp_restore_state:
        movem.l (%sp)+,%d0-%d2/%a0
        move.w  (%sp)+,%ccr
        jmp     0x0000f670

/* The payload is the mutable twelve-byte suffix of each sixteen-byte row:
 * score, three ASCII initials, character, level, and three zero bytes. */
score_record_address:
        move.l  %d2,-(%sp)
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #6,%d1
        move.w  %d1,%d2
        andi.w  #0x00ff,%d2
        lsl.w   #4,%d2
        swap    %d1
        andi.w  #0x0007,%d1
        add.w   %d1,%d1
        lea     0x00ffeac0,%a0
        adda.w  %d2,%a0
        lea     4(%a0,%d1.w),%a0
        move.l  (%sp)+,%d2
        rts

score_record_validate:
        moveq   #0,%d1
        move.w  %d3,%d1
        divu.w  #6,%d1
        swap    %d1
        andi.w  #0x000f,%d1
        cmpi.w  #2,%d1
        bcs   .avsp_bcd
        beq   .avsp_two_initials
        cmpi.w  #3,%d1
        beq   .avsp_third_initial
        cmpi.w  #4,%d1
        beq   .avsp_level
        tst.w   %d0
        beq   .avsp_valid
        bra   .avsp_invalid

.avsp_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi   .avsp_invalid
        cmpi.w  #0x9090,%d1
        bhi   .avsp_invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi   .avsp_invalid
        cmpi.w  #0x0909,%d1
        bhi   .avsp_invalid
        bra   .avsp_valid

.avsp_two_initials:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .avsp_check_initial
        bne   .avsp_invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        bsr.s   .avsp_check_initial
        bne   .avsp_invalid
        bra   .avsp_valid

.avsp_third_initial:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   .avsp_check_initial
        bne   .avsp_invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        cmpi.w  #3,%d1
        bhi   .avsp_invalid
        bra   .avsp_valid

.avsp_level:
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        bne   .avsp_invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.b  #8,%d1
        bhi   .avsp_invalid
        bra   .avsp_valid

/* Native initials alphabet at $F764: A-Z, comma, period, question mark,
 * space, and #. */
.avsp_check_initial:
        cmpi.w  #'A',%d1
        bcs   .avsp_initial_punct
        cmpi.w  #'Z',%d1
        bls   .avsp_initial_valid
.avsp_initial_punct:
        cmpi.w  #' ',%d1
        beq   .avsp_initial_valid
        cmpi.w  #'#',%d1
        beq   .avsp_initial_valid
        cmpi.w  #',',%d1
        beq   .avsp_initial_valid
        cmpi.w  #'.',%d1
        beq   .avsp_initial_valid
        cmpi.w  #'?',%d1
        beq   .avsp_initial_valid
        moveq   #1,%d1
        rts
.avsp_initial_valid:
        moveq   #0,%d1
        rts
.avsp_invalid:
        moveq   #1,%d1
        rts
.avsp_valid:
        moveq   #0,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
