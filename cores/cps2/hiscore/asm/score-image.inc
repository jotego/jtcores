/* Shared 2 KiB score-extension format and copy/CRC routines.
 * Title source must define SCORE_RAM and SCORE_BEST_RAM before including this.
 */
        .include "cores/cps2/hiscore/asm/score-layout.inc"
        .globl  score_parallel_backend
        .set    score_parallel_backend,1

        .equ    SCORE_PROFILE_ID,    SCORE_PROFILE
        .ifndef SCORE_ROW_COUNT
        .equ    SCORE_ROW_COUNT,     6
        .endif
        .ifndef SCORE_ROWS_BYTES
        .equ    SCORE_ROWS_BYTES,    48
        .endif
        .ifndef SCORE_ROW_LONGS
        .equ    SCORE_ROW_LONGS,     SCORE_ROWS_BYTES/4
        .endif
        .ifndef SCORE_AUX_BYTES
        .equ    SCORE_AUX_BYTES,     4
        .endif
        .ifndef SCORE_AUX_LONGS
        .equ    SCORE_AUX_LONGS,     SCORE_AUX_BYTES/4
        .endif
        .ifndef SCORE_PAYLOAD_BYTES
        .equ    SCORE_PAYLOAD_BYTES, SCORE_ROWS_BYTES+SCORE_AUX_BYTES
        .endif
        .ifndef SCORE_AUX_RAM
        .equ    SCORE_AUX_RAM,       SCORE_BEST_RAM
        .endif
        .ifndef SCORE_RAW12
        .equ    SCORE_RAW12,         0
        .endif
        .if SCORE_PAYLOAD_BYTES != SCORE_ROWS_BYTES+SCORE_AUX_BYTES
        .error "CPS2 score payload must include every row and auxiliary byte"
        .endif

/* Restore only after the native initializer has installed valid defaults. */
        .globl  score_restore
score_restore:
        move.w  %sr,-(%sp)
        movem.l %d0-%d7/%a0-%a4,-(%sp)
        lea     SCORE_NVM_EXTENSION,%a2
        cmpi.w  #0x4853,SCORE_MARKER(%a2)
        bne     .restore_done
        cmpi.b  #SCORE_FORMAT_VERSION,0(%a2)
        bne     .restore_done
        cmpi.b  #SCORE_PROFILE_ID,1(%a2)
        bne     .restore_done
        cmpi.w  #SCORE_PAYLOAD_BYTES,2(%a2)
        bne     .restore_done

        /* CRC-16/CCITT-FALSE covers bytes 0..3 and the full padded payload. */
        bsr     score_crc
        cmp.w   4(%a2),%d0
        bne     .restore_done

        lea     6(%a2),%a0
        lea     6+SCORE_ROWS_BYTES(%a2),%a3
        bsr     score_validate_fields
        tst.l   %d0
        bne     .restore_done

        lea     6(%a2),%a0
        lea     SCORE_RAM,%a1
        moveq   #SCORE_ROW_LONGS-1,%d7
.restore_rows:
        move.l  (%a0)+,(%a1)+
        dbra    %d7,.restore_rows
.if SCORE_RAW12
        lea     SCORE_AUX_RAM,%a1
        moveq   #SCORE_AUX_LONGS-1,%d7
.restore_aux:
        move.l  (%a0)+,(%a1)+
        dbra    %d7,.restore_aux
.else
        lea     SCORE_BEST_RAM,%a1
        move.l  (%a0),(%a1)
.endif
.restore_done:
        movem.l (%sp)+,%d0-%d7/%a0-%a4
        move.w  (%sp)+,%ccr
        rts

/* Commit marker is invalidated first and written last. EEPROM settings are untouched. */
        .globl  score_save
score_save:
        move.w  %sr,-(%sp)
        movem.l %d0-%d7/%a0-%a4,-(%sp)
        lea     SCORE_RAM,%a0
        lea     SCORE_AUX_RAM,%a3
        bsr     score_validate_fields
        tst.l   %d0
        bne     .save_done
        lea     SCORE_NVM_EXTENSION,%a2
        cmpi.w  #0x4853,SCORE_MARKER(%a2)
        bne     .write_image
        cmpi.b  #SCORE_FORMAT_VERSION,0(%a2)
        bne     .write_image
        cmpi.b  #SCORE_PROFILE_ID,1(%a2)
        bne     .write_image
        cmpi.w  #SCORE_PAYLOAD_BYTES,2(%a2)
        bne     .write_image
        /* A matching payload is reusable only when its saved CRC is sound. */
        bsr     score_crc
        cmp.w   4(%a2),%d0
        bne     .write_image
        /* Avoid touching NVRAM when the finalized leaderboard is unchanged. */
        lea     6(%a2),%a0
        lea     SCORE_RAM,%a1
        moveq   #SCORE_ROW_LONGS-1,%d7
.compare_rows:
        cmpm.l  (%a0)+,(%a1)+
        bne     .write_image
        dbra    %d7,.compare_rows
.if SCORE_RAW12
        lea     SCORE_AUX_RAM,%a1
        moveq   #SCORE_AUX_LONGS-1,%d7
.compare_aux:
        cmpm.l  (%a0)+,(%a1)+
        bne     .write_image
        dbra    %d7,.compare_aux
        bra     .save_done
.else
        lea     SCORE_BEST_RAM,%a1
        cmpm.l  (%a0)+,(%a1)+
        beq     .save_done
.endif
.write_image:
        lea     SCORE_NVM_EXTENSION,%a2
        clr.w   SCORE_MARKER(%a2)
        move.b  #SCORE_FORMAT_VERSION,0(%a2)
        move.b  #SCORE_PROFILE_ID,1(%a2)
        move.w  #SCORE_PAYLOAD_BYTES,2(%a2)

        lea     SCORE_RAM,%a0
        lea     6(%a2),%a1
        moveq   #SCORE_ROW_LONGS-1,%d7
.save_rows:
        move.l  (%a0)+,(%a1)+
        dbra    %d7,.save_rows
.if SCORE_RAW12
        lea     SCORE_AUX_RAM,%a0
        moveq   #SCORE_AUX_LONGS-1,%d7
.save_aux:
        move.l  (%a0)+,(%a1)+
        dbra    %d7,.save_aux
.else
        lea     SCORE_BEST_RAM,%a0
        move.l  (%a0),(%a1)
.endif

        /* Canonical zero padding makes the image deterministic. */
        lea     6+SCORE_PAYLOAD_BYTES(%a2),%a1
        moveq   #0,%d0
        move.w  #((SCORE_PAYLOAD_SIZE-SCORE_PAYLOAD_BYTES)/4)-1,%d7
.save_padding:
        move.l  %d0,(%a1)+
        dbra    %d7,.save_padding

        bsr     score_crc
        move.w  %d0,4(%a2)
        move.w  #0x4853,SCORE_MARKER(%a2)
        bra     .save_exit
.save_done:
        /* Validation failure leaves the prior image and commit marker intact. */
.save_exit:
        movem.l (%sp)+,%d0-%d7/%a0-%a4
        move.w  (%sp)+,%ccr
        rts

        .include "cores/cps2/hiscore/asm/score-crc.inc"

/* Validate display names while retaining each title's complete native rows. */
score_validate_fields:
        moveq   #0,%d0
.if SCORE_RAW12
        moveq   #SCORE_ROW_COUNT-1,%d7
.validate_raw12_row:
        bsr     score_validate_raw12_record
        tst.l   %d0
        bne     .invalid_fields
        dbra    %d7,.validate_raw12_row
        /* The auxiliary best/display record is independent of row zero. */
        movea.l %a3,%a0
        bsr     score_validate_raw12_record
        rts

/* A0 points to a 12-byte record: seven BCD digits, three glyphs, a NUL or
 * space pad, and four preserved metadata bytes. The leading BCD nibble must
 * be zero. NUL is excluded from all three displayed glyph cells. */
score_validate_raw12_record:
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        andi.w  #0x00f0,%d1
        bne     .invalid_fields
        moveq   #0,%d1
        move.b  -1(%a0),%d1
        andi.w  #0x000f,%d1
        cmpi.w  #9,%d1
        bhi     .invalid_fields
        moveq   #2,%d5
.validate_raw12_score_byte:
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        move.w  %d1,%d2
        andi.w  #0x00f0,%d2
        cmpi.w  #0x0090,%d2
        bhi     .invalid_fields
        andi.w  #0x000f,%d1
        cmpi.w  #9,%d1
        bhi     .invalid_fields
        dbra    %d5,.validate_raw12_score_byte

        moveq   #2,%d6
.validate_raw12_glyph:
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        beq     .invalid_fields
        cmpi.b  #0x20,%d1
        beq     .raw12_glyph_ok
        cmpi.b  #0x2e,%d1
        beq     .raw12_glyph_ok
        cmpi.b  #0x2c,%d1
        beq     .raw12_glyph_ok
        cmpi.b  #0x26,%d1
        beq     .raw12_glyph_ok
        cmpi.b  #0x41,%d1
        bcs     .invalid_fields
        cmpi.b  #0x5a,%d1
        bhi     .invalid_fields
.raw12_glyph_ok:
        dbra    %d6,.validate_raw12_glyph
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        beq     .raw12_pad_ok
        cmpi.b  #0x20,%d1
        bne     .invalid_fields
.raw12_pad_ok:
        lea     4(%a0),%a0
        moveq   #0,%d0
        rts
.else
        moveq   #SCORE_ROW_COUNT-1,%d7
.validate_row:
        moveq   #3,%d6
.validate_score_byte:
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        move.w  %d1,%d2
        andi.w  #0x00f0,%d2
        cmpi.w  #0x0090,%d2
        bhi     .invalid_fields
        andi.w  #0x000f,%d1
        cmpi.w  #9,%d1
        bhi     .invalid_fields
        dbra    %d6,.validate_score_byte

        moveq   #2,%d6
.validate_initial:
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        cmpi.b  #0x20,%d1
        beq     .initial_ok
        cmpi.b  #0x2e,%d1
        beq     .initial_ok
        cmpi.b  #0x41,%d1
        bcs     .invalid_fields
        cmpi.b  #0x5a,%d1
        bhi     .invalid_fields
.initial_ok:
        dbra    %d6,.validate_initial
        cmpi.b  #0x20,(%a0)+
        bne     .invalid_fields
        dbra    %d7,.validate_row

        movea.l %a3,%a0
        moveq   #3,%d6
.validate_best_byte:
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        move.w  %d1,%d2
        andi.w  #0x00f0,%d2
        cmpi.w  #0x0090,%d2
        bhi     .invalid_fields
        andi.w  #0x000f,%d1
        cmpi.w  #9,%d1
        bhi     .invalid_fields
        dbra    %d6,.validate_best_byte
        rts
.endif
.invalid_fields:
        moveq   #1,%d0
        rts
