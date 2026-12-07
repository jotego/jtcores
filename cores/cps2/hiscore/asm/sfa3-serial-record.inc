/* SFA3 schema-2 93C86 record protocol. The 1,893 logical payload bytes are
 * streamed as 947 words; only the final low alignment byte is zero padding. */
        .equ    SFA3_EE_HEADER_WORD,  64
        .equ    SFA3_EE_CRC_WORD,     66
        .equ    SFA3_EE_PAYLOAD_WORD, 67
        .equ    SFA3_EE_LAST_WORD,    1013
        .equ    SFA3_EE_PAD_FIRST,   1014
        .equ    SFA3_EE_PAD_LAST,    1022
        .equ    SFA3_EE_MARKER_WORD, 1023
        .equ    SFA3_EE_MARKER,    0x4853
        .equ    SFA3_EE_HEADER,    0x0205

/* D0 byte, D7 running CCITT-FALSE CRC. */
sfa3_crc_byte:
        moveq   #0,%d1
        move.b  %d0,%d1
        lsl.w   #8,%d1
        eor.w   %d1,%d7
        moveq   #7,%d2
.sfa3_crc_bit:
        add.w   %d7,%d7
        bcc.s   .sfa3_crc_next
        eori.w  #0x1021,%d7
.sfa3_crc_next:
        dbra    %d2,.sfa3_crc_bit
        rts

/* D0 canonical word, high byte first. */
sfa3_crc_word:
        move.w  %d0,-(%sp)
        lsr.w   #8,%d0
        bsr     sfa3_crc_byte
        move.w  (%sp),%d0
        andi.w  #0x00ff,%d0
        bsr     sfa3_crc_byte
        addq.l  #2,%sp
        rts

/* Restore only after marker, header, CRC, field values and padding validate.
 * First pass checks the full record without native writes; second applies. */
        .globl  score_serial_restore
score_serial_restore:
        move.w  %sr,-(%sp)
        movem.l %d0-%d7/%a0-%a4,-(%sp)
        moveq   #0,%d0
        move.b  SCORE_EE_BUSY_OFFSET(%a5),%d0
        move.w  %d0,-(%sp)
        move.b  #1,SCORE_EE_BUSY_OFFSET(%a5)

        move.w  #SFA3_EE_MARKER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SFA3_EE_MARKER,%d0
        bne     .sfa3_restore_done
        move.w  #SFA3_EE_HEADER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SFA3_EE_HEADER,%d0
        bne     .sfa3_restore_done
        moveq   #-1,%d7
        bsr     sfa3_crc_word
        move.w  #SFA3_EE_HEADER_WORD+1,%d4
        bsr     score_ee_read_word
        cmpi.w  #SFA3_PAYLOAD_SIZE,%d0
        bne     .sfa3_restore_done
        bsr     sfa3_crc_word
        move.w  #SFA3_EE_CRC_WORD,%d4
        bsr     score_ee_read_word
        movea.w %d0,%a3             /* expected CRC */

        move.w  #SFA3_EE_PAYLOAD_WORD,%a4
        moveq   #0,%d3
        moveq   #0,%d4             /* stream validator accumulator */
        moveq   #0,%d5
        moveq   #0,%d6
.sfa3_restore_scan:
        move.w  %d4,-(%sp)
        move.w  %a4,%d4
        bsr     score_ee_read_word
        move.w  (%sp)+,%d4
        move.w  %d0,-(%sp)
        move.w  %d7,-(%sp)
        bsr     sfa3_stream_validate_word
        move.w  (%sp)+,%d7
        tst.w   %d1
        bne     .sfa3_restore_bad_word
        move.w  (%sp)+,%d0
        cmpi.w  #SFA3_STREAM_WORDS-1,%d3
        beq.s   .sfa3_restore_crc_last
        bsr     sfa3_crc_word
        bra.s   .sfa3_restore_scan_next
.sfa3_restore_crc_last:
        lsr.w   #8,%d0             /* exclude the final alignment byte */
        bsr     sfa3_crc_byte
.sfa3_restore_scan_next:
        addq.w  #1,%a4
        addq.w  #1,%d3
        cmpi.w  #SFA3_STREAM_WORDS,%d3
        bne     .sfa3_restore_scan
        tst.w   %d4
        bne     .sfa3_restore_done
        tst.w   %d5
        bne     .sfa3_restore_done
        tst.w   %d6
        bne     .sfa3_restore_done
        cmp.w   %a3,%d7
        bne     .sfa3_restore_done

        move.w  #SFA3_EE_PAD_FIRST,%a4
.sfa3_restore_padding:
        move.w  %a4,%d4
        bsr     score_ee_read_word
        tst.w   %d0
        bne     .sfa3_restore_done
        addq.w  #1,%a4
        move.w  %a4,%d4
        cmpi.w  #SFA3_EE_PAD_LAST+1,%d4
        bne     .sfa3_restore_padding

        /* All validation is complete; stock defaults already initialized RAM. */
        move.w  #SFA3_EE_PAYLOAD_WORD,%a4
        moveq   #0,%d3
.sfa3_restore_apply:
        move.w  %a4,%d4
        bsr     score_ee_read_word
        bsr     sfa3_stream_apply_word
        addq.w  #1,%a4
        addq.w  #1,%d3
        cmpi.w  #SFA3_STREAM_WORDS,%d3
        bne     .sfa3_restore_apply
.sfa3_restore_done:
        move.w  (%sp)+,%d0
        move.b  %d0,SCORE_EE_BUSY_OFFSET(%a5)
        movem.l (%sp)+,%d0-%d7/%a0-%a4
        move.w  (%sp)+,%ccr
        rts
.sfa3_restore_bad_word:
        addq.l  #2,%sp
        bra     .sfa3_restore_done

/* Save validates native fields first, streams CRC and exact comparison, then
 * invalidates the marker and commits it last. No image-sized RAM buffer. */
        .globl  score_serial_save
score_serial_save:
        move.w  %sr,-(%sp)
        movem.l %d0-%d7/%a0-%a4,-(%sp)
        lea     SFA3_RAM,%a0
        bsr     sfa3_validate_native
        tst.l   %d0
        bne     .sfa3_save_done
        moveq   #0,%d0
        move.b  SCORE_EE_BUSY_OFFSET(%a5),%d0
        move.w  %d0,-(%sp)
        move.b  #1,SCORE_EE_BUSY_OFFSET(%a5)

        moveq   #-1,%d7
        move.w  #SFA3_EE_HEADER,%d0
        bsr     sfa3_crc_word
        move.w  #SFA3_PAYLOAD_SIZE,%d0
        bsr     sfa3_crc_word
        moveq   #0,%d3
.sfa3_save_crc:
        move.w  %d7,-(%sp)
        bsr     sfa3_stream_get_word
        move.w  (%sp)+,%d7
        cmpi.w  #SFA3_STREAM_WORDS-1,%d3
        beq.s   .sfa3_save_crc_last
        bsr     sfa3_crc_word
        bra.s   .sfa3_save_crc_next
.sfa3_save_crc_last:
        lsr.w   #8,%d0
        bsr     sfa3_crc_byte
.sfa3_save_crc_next:
        addq.w  #1,%d3
        cmpi.w  #SFA3_STREAM_WORDS,%d3
        bne     .sfa3_save_crc
        movea.w %d7,%a3             /* record CRC */

        /* Existing record must match header, CRC, every payload word, padding. */
        move.w  #SFA3_EE_MARKER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SFA3_EE_MARKER,%d0
        bne     .sfa3_save_write
        move.w  #SFA3_EE_HEADER_WORD,%d4
        bsr     score_ee_read_word
        cmpi.w  #SFA3_EE_HEADER,%d0
        bne     .sfa3_save_write
        move.w  #SFA3_EE_HEADER_WORD+1,%d4
        bsr     score_ee_read_word
        cmpi.w  #SFA3_PAYLOAD_SIZE,%d0
        bne     .sfa3_save_write
        move.w  #SFA3_EE_CRC_WORD,%d4
        bsr     score_ee_read_word
        cmp.w   %a3,%d0
        bne     .sfa3_save_write
        move.w  #SFA3_EE_PAYLOAD_WORD,%a4
        moveq   #0,%d3
.sfa3_save_compare:
        move.w  %d3,-(%sp)
        bsr     sfa3_stream_get_word
        move.w  %d0,-(%sp)
        move.w  %a4,%d4
        bsr     score_ee_read_word
        cmp.w   (%sp)+,%d0
        beq.s   .sfa3_save_same_word
        addq.l  #2,%sp             /* discard saved word index */
        bra     .sfa3_save_write
.sfa3_save_same_word:
        move.w  (%sp)+,%d3
        addq.w  #1,%a4
        addq.w  #1,%d3
        cmpi.w  #SFA3_STREAM_WORDS,%d3
        bne     .sfa3_save_compare
        move.w  #SFA3_EE_PAD_FIRST,%a4
.sfa3_save_compare_padding:
        move.w  %a4,%d4
        bsr     score_ee_read_word
        tst.w   %d0
        bne     .sfa3_save_write
        addq.w  #1,%a4
        move.w  %a4,%d4
        cmpi.w  #SFA3_EE_PAD_LAST+1,%d4
        bne     .sfa3_save_compare_padding
        bra     .sfa3_save_skip

.sfa3_save_write:
        bsr     score_ee_write_enable
        move.w  #SFA3_EE_MARKER_WORD,%d4
        moveq   #0,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .sfa3_save_disable
        move.w  #SFA3_EE_HEADER_WORD,%d4
        move.w  #SFA3_EE_HEADER,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .sfa3_save_disable
        move.w  #SFA3_EE_HEADER_WORD+1,%d4
        move.w  #SFA3_PAYLOAD_SIZE,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .sfa3_save_disable
        move.w  #SFA3_EE_CRC_WORD,%d4
        move.w  %a3,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .sfa3_save_disable
        move.w  #SFA3_EE_PAYLOAD_WORD,%a4
        moveq   #0,%d3
.sfa3_save_payload:
        bsr     sfa3_stream_get_word
        move.w  %a4,%d4
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .sfa3_save_disable
        addq.w  #1,%a4
        addq.w  #1,%d3
        cmpi.w  #SFA3_STREAM_WORDS,%d3
        bne     .sfa3_save_payload
        move.w  #SFA3_EE_PAD_FIRST,%d4
        moveq   #0,%d0
        moveq   #SFA3_EE_PAD_LAST-SFA3_EE_PAD_FIRST,%d5
.sfa3_save_padding:
        bsr     score_ee_write_word
        tst.w   %d1
        bne     .sfa3_save_disable
        addq.w  #1,%d4
        dbra    %d5,.sfa3_save_padding
        move.w  #SFA3_EE_MARKER_WORD,%d4
        move.w  #SFA3_EE_MARKER,%d0
        bsr     score_ee_write_word
.sfa3_save_disable:
        bsr     score_ee_write_disable
.sfa3_save_skip:
        move.w  (%sp)+,%d0
        move.b  %d0,SCORE_EE_BUSY_OFFSET(%a5)
.sfa3_save_done:
        movem.l (%sp)+,%d0-%d7/%a0-%a4
        move.w  (%sp)+,%ccr
        rts
