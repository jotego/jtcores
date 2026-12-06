/* Street Fighter Alpha 3, Europe 980904 serial EEPROM high-score profile. */
        .equ    SCORE_PROFILE_ID,    5
        .equ    SFA3_RAM,            0x00ff23be
        .equ    SFA3_ROWS,           174
        .equ    SFA3_ROW_SIZE,       16
        .equ    SFA3_FIXED_SIZE,     1392
        .equ    SFA3_PACKED_SIZE,    501
        .equ    SFA3_PAYLOAD_SIZE,   1893
        .equ    SCORE_EE_STOCK_FRAME,  0x000022fc
        .equ    SCORE_EE_STOCK_CLOCK,  0x0000232a
        .equ    SCORE_EE_STOCK_OUTPUT, 0x00002334
        .equ    SCORE_EE_STOCK_WAIT,  sfa3_serial_wait
        .equ    SCORE_EE_BUSY_OFFSET, 0x0087
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* Native 6-group initializer: replace its first LEA/MOVEQ, replay both,
 * continue untouched setup, then overlay the validated EEPROM record. */
        .globl  score_serial_defaults
score_serial_defaults:
        lea     -23618(%a5),%a1
        moveq   #5,%d5
        jsr     0x00025a66
        rts

        .globl  sfa3_restore_entry
sfa3_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

/* Common named/no-name finalizer at $8570. Preserve its native status/tail. */
        .globl  sfa3_completion_entry
sfa3_completion_entry:
        addq.b  #2,0x0104(%fp)
        moveq   #0,%d0
        move.w  %sr,-(%sp)
        movem.l %d0-%d3/%a0-%a1,-(%sp)
        bsr     sfa3_should_commit
        tst.w   %d0
        beq.s   .sfa3_completion_skip
        movem.l (%sp)+,%d0-%d3/%a0-%a1
        move.w  (%sp)+,%ccr
        bsr     score_serial_save
        jmp     0x00008576
.sfa3_completion_skip:
        movem.l (%sp)+,%d0-%d3/%a0-%a1
        move.w  (%sp)+,%ccr
        jmp     0x00008576

/* Save only a completed row that remains in the physical ranking rows. An
 * actively edited opponent with a provisional qualifying rank owns the next
 * completion; otherwise this player's final row can be committed now. */
sfa3_should_commit:
        moveq   #0,%d0
        moveq   #0,%d1
        move.b  0x016c(%fp),%d1
        moveq   #0,%d2
        move.b  0x016d(%fp),%d2
        cmpi.w  #29,%d1
        bcs.s   .sfa3_own_qualifies
        cmpi.w  #29,%d2
        bcc.s   .sfa3_commit_done
.sfa3_own_qualifies:
        move.w  0x00ff23bc,%d3
        tst.b   0x0101(%fp)
        bne.s   .sfa3_peer_8800
        lea     0x00ff8800,%a0
        bra.s   .sfa3_peer_check
.sfa3_peer_8800:
        lea     0x00ff8400,%a0
.sfa3_peer_check:
        tst.b   0x0100(%a0)
        bne.s   .sfa3_commit_yes
        cmpi.w  #0x0802,0x0104(%a0)
        bne.s   .sfa3_commit_yes
        moveq   #0,%d1
        move.b  0x016c(%a0),%d1
        cmp.w   %d3,%d1
        bcs.s   .sfa3_commit_done
        moveq   #0,%d2
        move.b  0x016d(%a0),%d2
        cmp.w   %d3,%d2
        bcc.s   .sfa3_commit_yes
        bra.s   .sfa3_commit_done
.sfa3_commit_yes:
        moveq   #1,%d0
.sfa3_commit_done:
        rts

sfa3_serial_wait:
        jsr     0x000022c8
        move.w  %d0,%d1
        rts

        .include "cores/cps2/hiscore/asm/sfa3-serial-stream.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
        .include "cores/cps2/hiscore/asm/sfa3-serial-record.inc"

sfa3_validate_native:
        moveq   #0,%d4
        moveq   #28,%d3
        move.w  #SFA3_ROWS-1,%d7
.validate_native_row:
        move.l  (%a0),%d0
        bsr     sfa3_validate_bcd_score
        tst.w   %d0
        bne     .native_invalid
        moveq   #0,%d0
        move.b  4(%a0),%d0
        cmpi.w  #45,%d0
        bhi     .native_invalid
        moveq   #0,%d0
        move.b  5(%a0),%d0
        cmpi.w  #45,%d0
        bhi     .native_invalid
        moveq   #0,%d0
        move.b  6(%a0),%d0
        cmpi.w  #45,%d0
        bhi     .native_invalid
        cmpi.b  #45,7(%a0)
        bne     .native_invalid
        moveq   #0,%d0
        move.b  8(%a0),%d0
        cmpi.w  #31,%d0
        bhi     .native_invalid
        cmpi.w  #18,%d0
        beq     .native_invalid
        cmpi.w  #19,%d0
        beq     .native_invalid
        cmpi.w  #20,%d0
        beq     .native_invalid
        cmpi.w  #23,%d0
        beq     .native_invalid
        moveq   #0,%d0
        move.b  9(%a0),%d0
        cmpi.w  #1,%d0
        bhi     .native_invalid
        moveq   #0,%d0
        move.b  10(%a0),%d0
        cmpi.w  #0xff,%d0
        beq.s   .native_selector_ok
        cmpi.w  #1,%d0
        bhi     .native_invalid
.native_selector_ok:
        moveq   #0,%d0
        move.b  11(%a0),%d0
        cmpi.w  #99,%d0
        bhi     .native_invalid
        moveq   #0,%d0
        move.b  12(%a0),%d0
        cmpi.w  #29,%d0
        bhi     .native_invalid
        tst.b   13(%a0)
        bne     .native_invalid
        tst.b   14(%a0)
        bne     .native_invalid
        cmp.b   15(%a0),%d4
        bne     .native_invalid
        lea     SFA3_ROW_SIZE(%a0),%a0
        dbra    %d3,.native_same_group
        addq.b  #1,%d4
        moveq   #28,%d3
.native_same_group:
        dbra    %d7,.validate_native_row
        moveq   #0,%d0
        rts
.native_invalid:
        moveq   #1,%d0
        rts

/* D0.L holds the native 8-nibble score. The leading nibble is zero; the
 * remaining seven packed-BCD digits must each be 0..9. */
sfa3_validate_bcd_score:
        move.l  %d0,%d1
        swap    %d1
        lsr.w   #8,%d1
        lsr.w   #4,%d1
        andi.w  #0x000f,%d1
        bne.s   .score_bcd_bad
        move.l  %d0,%d2
        andi.l  #0x0fffffff,%d2
        moveq   #6,%d1
.score_bcd_digit:
        move.w  %d2,%d0
        andi.w  #0x000f,%d0
        cmpi.w  #9,%d0
        bhi.s   .score_bcd_bad
        lsr.l   #4,%d2
        dbra    %d1,.score_bcd_digit
        moveq   #0,%d0
        rts
.score_bcd_bad:
        moveq   #1,%d0
        rts
