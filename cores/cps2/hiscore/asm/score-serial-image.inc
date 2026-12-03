/* SSF2T schema-2 score image. The original 64 EEPROM words (128 bytes) are
 * never modified by this code. The compact record occupies words 64..92;
 * the commit marker is word 1023. CRC-16/CCITT-FALSE covers the four header
 * bytes and all 52 payload bytes. No staging buffer is allocated: restore
 * validates each streamed word before applying it in a second pass.
 */
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
        .equ    SCORE_PROFILE_ID,       SCORE_PROFILE
        .equ    SCORE_ROW_COUNT,        6
        .equ    SCORE_ROWS_BYTES,       SCORE_ROW_COUNT*8
        .equ    SCORE_BEST_BYTES,       4
        .equ    SCORE_PAYLOAD_BYTES,    SCORE_ROWS_BYTES+SCORE_BEST_BYTES
        .equ    SCORE_EE_HEADER_WORD,   64
        .equ    SCORE_EE_CRC_WORD,      66
        .equ    SCORE_EE_PAYLOAD_WORD,  67
        .equ    SCORE_EE_MARKER_WORD,   1023
        .equ    SCORE_EE_MARKER,        0x4853
        .equ    SCORE_FORMAT_VERSION,   2
        .equ    SCORE_SERIAL_HEADER,    (SCORE_FORMAT_VERSION*256)+SCORE_PROFILE_ID

/* One byte update, D0 low byte in, D6 is the running CCITT-FALSE CRC. */
score_serial_crc_byte:
        moveq   #0,%d1
        move.b  %d0,%d1
        lsl.w   #8,%d1
        eor.w   %d1,%d6
        moveq   #7,%d2
.score_crc_bit:
        add.w   %d6,%d6
        bcc     .score_crc_no_poly
        eori.w  #0x1021,%d6
.score_crc_no_poly:
        dbra    %d2,.score_crc_bit
        rts

/* One canonical big-endian logical/file word, bytes high then low. */
score_serial_crc_word:
        move.w  %d0,-(%sp)
        lsr.w   #8,%d0
        bsr     score_serial_crc_byte
        move.w  (%sp),%d0
        andi.w  #0x00ff,%d0
        bsr     score_serial_crc_byte
        addq.l  #2,%sp
        rts

/* Read a valid image only after stock settings/table initialization. */
        .globl  score_serial_restore
score_serial_restore:
        .globl  score_restore
        .set    score_restore,score_serial_restore
        move.w  %sr,-(%sp)
        movem.l %d0-%d7/%a0-%a4,-(%sp)
        moveq   #0,%d0
        move.b  SCORE_EE_BUSY_OFFSET(%a5),%d0
        move.w  %d0,-(%sp)
        move.b  #1,SCORE_EE_BUSY_OFFSET(%a5)

        move.w  #SCORE_EE_MARKER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_EE_MARKER,%d0
        bne     .serial_restore_done

        move.w  #SCORE_EE_HEADER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_SERIAL_HEADER,%d0
        bne     .serial_restore_done
        move.w  #0xffff,%d6
        bsr     score_serial_crc_word

        move.w  #SCORE_EE_HEADER_WORD+1,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_PAYLOAD_BYTES,%d0
        bne     .serial_restore_done
        bsr     score_serial_crc_word

        move.w  #SCORE_EE_CRC_WORD,%d4
        bsr     score_ee_read_word
        move.w  %d0,%d5
        move.w  #SCORE_EE_PAYLOAD_WORD,%d4
        moveq   #SCORE_PAYLOAD_BYTES/2-1,%d7
        moveq   #0,%d3
.serial_crc_payload:
        bsr     score_ee_read_word
        movea.w %d0,%a4
        bsr     score_serial_crc_word
        bsr     score_serial_validate_payload_word
        tst.w   %d0
        bne     .serial_restore_done
        addq.w  #1,%d3
        addq.w  #1,%d4
        dbra    %d7,.serial_crc_payload
        cmp.w   %d5,%d6
        bne     .serial_restore_done

        /* CRC and field checks passed; now apply rows and independent best. */
        move.w  #SCORE_EE_PAYLOAD_WORD,%d4
        lea     SCORE_RAM,%a0
        moveq   #SCORE_ROWS_BYTES/2-1,%d7
.serial_restore_rows:
        bsr     score_ee_read_word
        move.w  %d0,(%a0)+
        addq.w  #1,%d4
        dbra    %d7,.serial_restore_rows
        lea     SCORE_BEST_RAM,%a0
        moveq   #SCORE_BEST_BYTES/2-1,%d7
.serial_restore_best:
        bsr     score_ee_read_word
        move.w  %d0,(%a0)+
        addq.w  #1,%d4
        dbra    %d7,.serial_restore_best

.serial_restore_done:
        move.w  (%sp)+,%d0
        move.b  %d0,SCORE_EE_BUSY_OFFSET(%a5)
        movem.l (%sp)+,%d0-%d7/%a0-%a4
        move.w  (%sp)+,%ccr
        rts

/* Save finalized rows without scanning or rewriting the unused EEPROM tail. */
        .globl  score_serial_save
score_serial_save:
        .globl  score_save
        .set    score_save,score_serial_save
        move.w  %sr,-(%sp)
        movem.l %d0-%d7/%a0-%a4,-(%sp)
        lea     SCORE_RAM,%a0
        lea     SCORE_BEST_RAM,%a3
        bsr     score_validate_fields
        tst.l   %d0
        bne     .serial_save_done

        moveq   #0,%d0
        move.b  SCORE_EE_BUSY_OFFSET(%a5),%d0
        move.w  %d0,-(%sp)
        move.b  #1,SCORE_EE_BUSY_OFFSET(%a5)

        /* CRC over [version, profile, length] plus 52 bytes of live fields. */
        move.w  #0xffff,%d6
        move.w  #SCORE_SERIAL_HEADER,%d0
        bsr     score_serial_crc_word
        move.w  #SCORE_PAYLOAD_BYTES,%d0
        bsr     score_serial_crc_word
        lea     SCORE_RAM,%a0
        moveq   #SCORE_ROWS_BYTES/2-1,%d7
.serial_crc_save_rows:
        move.w  (%a0)+,%d0
        bsr     score_serial_crc_word
        dbra    %d7,.serial_crc_save_rows
        lea     SCORE_BEST_RAM,%a0
        moveq   #SCORE_BEST_BYTES/2-1,%d7
.serial_crc_save_best:
        move.w  (%a0)+,%d0
        bsr     score_serial_crc_word
        dbra    %d7,.serial_crc_save_best
        move.w  %d6,%d5

        /* Leave a fully valid identical image untouched. The payload is
         * compared byte-for-byte, so a bad stored CRC can never mask damage. */
        move.w  #SCORE_EE_MARKER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_EE_MARKER,%d0
        bne     .serial_save_write
        move.w  #SCORE_EE_HEADER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_SERIAL_HEADER,%d0
        bne     .serial_save_write
        move.w  #SCORE_EE_HEADER_WORD+1,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_PAYLOAD_BYTES,%d0
        bne     .serial_save_write
        move.w  #SCORE_EE_CRC_WORD,%d4
        bsr     score_ee_read_word
        cmp.w   %d5,%d0
        bne     .serial_save_write
        move.w  #SCORE_EE_PAYLOAD_WORD,%d4
        lea     SCORE_RAM,%a0
        moveq   #SCORE_ROWS_BYTES/2-1,%d7
.serial_save_compare_rows:
        bsr     score_ee_read_word
        cmp.w   (%a0)+,%d0
        bne     .serial_save_write
        addq.w  #1,%d4
        dbra    %d7,.serial_save_compare_rows
        lea     SCORE_BEST_RAM,%a0
        moveq   #SCORE_BEST_BYTES/2-1,%d7
.serial_save_compare_best:
        bsr     score_ee_read_word
        cmp.w   (%a0)+,%d0
        bne     .serial_save_write
        addq.w  #1,%d4
        dbra    %d7,.serial_save_compare_best
        bra     .serial_save_skip

.serial_save_write:
        bsr     score_ee_write_enable
        move.w  #SCORE_EE_MARKER_WORD,%d4
        moveq   #0,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .serial_save_abort

        move.w  #SCORE_EE_HEADER_WORD,%d4
        move.w  #SCORE_SERIAL_HEADER,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .serial_save_abort
        move.w  #SCORE_EE_HEADER_WORD+1,%d4
        move.w  #SCORE_PAYLOAD_BYTES,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .serial_save_abort
        move.w  #SCORE_EE_CRC_WORD,%d4
        move.w  %d5,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .serial_save_abort

        move.w  #SCORE_EE_PAYLOAD_WORD,%d4
        lea     SCORE_RAM,%a0
        moveq   #SCORE_ROWS_BYTES/2-1,%d7
.serial_save_rows:
        move.w  (%a0)+,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .serial_save_abort
        addq.w  #1,%d4
        dbra    %d7,.serial_save_rows
        lea     SCORE_BEST_RAM,%a0
        moveq   #SCORE_BEST_BYTES/2-1,%d7
.serial_save_best:
        move.w  (%a0)+,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .serial_save_abort
        addq.w  #1,%d4
        dbra    %d7,.serial_save_best

        move.w  #SCORE_EE_MARKER_WORD,%d4
        move.w  #SCORE_EE_MARKER,%d0
        bsr     score_ee_write_word
.serial_save_abort:
        bsr     score_ee_write_disable
.serial_save_skip:
        move.w  (%sp)+,%d0
        move.b  %d0,SCORE_EE_BUSY_OFFSET(%a5)
.serial_save_done:
        movem.l (%sp)+,%d0-%d7/%a0-%a4
        move.w  (%sp)+,%ccr
        rts

/* Validate one canonical payload word before live RAM is touched. D3 is its
 * zero-based word index; D0 is overwritten with 0 valid / 1 invalid. */
score_serial_validate_payload_word:
        cmpi.w  #SCORE_ROWS_BYTES/2,%d3
        bcc     .serial_validate_bcd_pair
        move.w  %d3,%d1
        andi.w  #3,%d1
        cmpi.w  #2,%d1
        beq     .serial_validate_initial_pair
        cmpi.w  #3,%d1
        beq     .serial_validate_initial_space
.serial_validate_bcd_pair:
        move.w  %a4,%d1
        lsr.w   #8,%d1
        bsr     score_serial_validate_bcd_byte
        tst.w   %d0
        bne     .serial_validate_word_return
        move.w  %a4,%d1
        andi.w  #0x00ff,%d1
        bsr     score_serial_validate_bcd_byte
        rts
.serial_validate_initial_pair:
        move.w  %a4,%d1
        lsr.w   #8,%d1
        bsr     score_serial_validate_initial
        tst.w   %d0
        bne     .serial_validate_word_return
        move.w  %a4,%d1
        andi.w  #0x00ff,%d1
        bsr     score_serial_validate_initial
        rts
.serial_validate_initial_space:
        move.w  %a4,%d1
        lsr.w   #8,%d1
        bsr     score_serial_validate_initial
        tst.w   %d0
        bne     .serial_validate_word_return
        move.w  %a4,%d1
        andi.w  #0x00ff,%d1
        cmpi.w  #0x20,%d1
        bne     .serial_validate_invalid
        moveq   #0,%d0
        rts
.serial_validate_word_return:
        rts
.serial_validate_invalid:
        moveq   #1,%d0
        rts

score_serial_validate_bcd_byte:
        move.w  %d1,%d2
        andi.w  #0x00f0,%d2
        cmpi.w  #0x0090,%d2
        bhi     .serial_validate_invalid
        andi.w  #0x000f,%d1
        cmpi.w  #9,%d1
        bhi     .serial_validate_invalid
        moveq   #0,%d0
        rts

score_serial_validate_initial:
        cmpi.w  #0x20,%d1
        beq     .serial_validate_initial_ok
        cmpi.w  #0x2e,%d1
        beq     .serial_validate_initial_ok
        cmpi.w  #0x41,%d1
        bcs     .serial_validate_invalid
        cmpi.w  #0x5a,%d1
        bhi     .serial_validate_invalid
.serial_validate_initial_ok:
        moveq   #0,%d0
        rts

/* Same field constraints as the parallel pilot; all 52 native bytes persist. */
score_validate_fields:
        moveq   #0,%d0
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
.invalid_fields:
        moveq   #1,%d0
        rts
