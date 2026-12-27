/* Ring of Destruction Europe 940902, x16 serial score record. */
        .equ    SCORE_PROFILE_ID,       4
        .equ    SCORE_EE_BUSY_OFFSET,    -3206
        .equ    SCORE_EE_STOCK_FRAME,   0x000acb0a
        .equ    SCORE_EE_STOCK_CLOCK,   0x000acb36
        .equ    SCORE_EE_STOCK_OUTPUT,  0x000acb48
        .equ    SCORE_EE_STOCK_WAIT,    ringdest_wait
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

        .equ    SCORE_PAYLOAD_WORDS,    44
        .equ    SCORE_RECORD_RESTORE_MAP, 1
        .equ    RING_ROWS_RAM,           0x00ff3c84
        .equ    RING_POINTER_BASE,       0xffff3c84
        .equ    RING_POINTERS,           0x00ff3c58
        .equ    RING_ROW_COUNT,          11
        .equ    RING_ROW_BYTES,          8

/* Re-run the stock builder at the displaced $24F8 call. */
        .globl  score_serial_defaults
score_serial_defaults:
        jsr     0x000dcc20
        rts

        .globl  ringdest_restore_entry
ringdest_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        jmp     0x000024fe

/* Replay the portrait write, the last byte in an accepted native insertion. */
        .globl  ringdest_insert_entry
ringdest_insert_entry:
        move.b  0x12(%a4),0x7(%a2)
        bsr     ringdest_save
        jmp     0x000af482

/* Preflight the native pointer permutation before any score-row dereference. */
ringdest_save:
        move.w  %sr,-(%sp)
        movem.l %d0-%d4/%d7/%a0,-(%sp)
        lea     RING_POINTERS,%a0
        moveq   #0,%d4
        moveq   #RING_ROW_COUNT-1,%d7
.ringdest_pointer_check:
        move.l  (%a0)+,%d1
        subi.l  #RING_POINTER_BASE,%d1
        bcs.s   .ringdest_pointer_bad
        cmpi.l  #((RING_ROW_COUNT-1)*RING_ROW_BYTES),%d1
        bhi.s   .ringdest_pointer_bad
        move.l  %d1,%d0
        andi.l  #RING_ROW_BYTES-1,%d0
        bne.s   .ringdest_pointer_bad
        lsr.l   #3,%d1
        bset    %d1,%d4
        bne.s   .ringdest_pointer_bad
        dbra    %d7,.ringdest_pointer_check
        cmpi.l  #0x000007ff,%d4
        bne.s   .ringdest_pointer_bad
        movem.l (%sp)+,%d0-%d4/%d7/%a0
        move.w  (%sp)+,%ccr
        bra     score_serial_save
.ringdest_pointer_bad:
        movem.l (%sp)+,%d0-%d4/%d7/%a0
        move.w  (%sp)+,%ccr
        rts

/* Return the settings wait status in the serial helper's D1 convention. */
ringdest_wait:
        jsr     0x000ac9d6
        move.w  %d0,%d1
        rts

/* Save follows the rotated logical ranking pointers. */
score_record_address:
        move.w  %d3,%d2
        lsr.w   #2,%d2
        lsl.w   #2,%d2
        lea     RING_POINTERS,%a0
        adda.w  %d2,%a0
        movea.l (%a0),%a0
        move.w  %d3,%d2
        andi.w  #3,%d2
        lsl.w   #1,%d2
        adda.w  %d2,%a0
        rts
.globl  score_record_restore_address
score_record_restore_address:
        move.w  %d3,%d2
        lsl.w   #1,%d2
        lea     RING_ROWS_RAM,%a0
        adda.w  %d2,%a0
        rts

/* Validate one canonical big-endian score word; preserve D0 and return Z. */
score_record_validate:
        move.w  %d3,%d2
        andi.w  #3,%d2
        cmpi.w  #2,%d2
        beq.s   .validate_initials
        cmpi.w  #3,%d2
        beq.s   .validate_portrait
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   ringdest_validate_bcd_byte
        tst.w   %d1
        bne.s   .record_invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        bsr.s   ringdest_validate_bcd_byte
        tst.w   %d1
        bne.s   .record_invalid
        bra.s   .record_valid
.validate_initials:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   ringdest_validate_initial
        tst.w   %d1
        bne.s   .record_invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        bsr.s   ringdest_validate_initial
        tst.w   %d1
        bne.s   .record_invalid
        bra.s   .record_valid
.validate_portrait:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        bsr.s   ringdest_validate_initial
        tst.w   %d1
        bne.s   .record_invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        cmpi.w  #13,%d1
        bhi.s   .record_invalid
.record_valid:
        moveq   #0,%d1
        rts
.record_invalid:
        moveq   #1,%d1
        rts

ringdest_validate_bcd_byte:
        move.w  %d1,%d2
        andi.w  #0x00f0,%d2
        cmpi.w  #0x0090,%d2
        bhi.s   .bcd_invalid
        andi.w  #0x000f,%d1
        cmpi.w  #9,%d1
        bhi.s   .bcd_invalid
        moveq   #0,%d1
        rts
.bcd_invalid:
        moveq   #1,%d1
        rts

ringdest_validate_initial:
        cmpi.w  #0x20,%d1
        beq.s   .initial_valid
        cmpi.w  #0x21,%d1
        beq.s   .initial_valid
        cmpi.w  #0x3f,%d1
        beq.s   .initial_valid
        cmpi.w  #0x2e,%d1
        beq.s   .initial_valid
        cmpi.w  #0xac,%d1
        beq.s   .initial_valid
        cmpi.w  #0xab,%d1
        beq.s   .initial_valid
        cmpi.w  #0x41,%d1
        bcs.s   .initial_invalid
        cmpi.w  #0x5a,%d1
        bhi.s   .initial_invalid
.initial_valid:
        moveq   #0,%d1
        rts
.initial_invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
