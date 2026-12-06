/* Fixed-length word records with a title-provided RAM map and validator.
 * D3 indexes the payload, D4 addresses EEPROM, and D6 accumulates CRC.
 * The validator takes D0 and returns Z when valid, preserving the word.
 */
        .equ    SCORE_RECORD_BASE,     64
        .equ    SCORE_RECORD_PAYLOAD,  67
        .equ    SCORE_RECORD_MARKER, 1023
        .equ    SCORE_RECORD_VALID, 0x4853
        .equ    SCORE_RECORD_HEADER, 0x0200+SCORE_PROFILE_ID

        .if SCORE_PAYLOAD_WORDS <= 0
        .error "Payload must contain at least one word"
        .endif
        .if SCORE_PAYLOAD_WORDS > SCORE_RECORD_MARKER-SCORE_RECORD_PAYLOAD
        .error "Payload exceeds EEPROM score record capacity"
        .endif

        .macro  score_record_enter
        move.w  %sr,-(%sp)
        movem.l %d0-%d7/%a0,-(%sp)
        .ifndef SCORE_EE_NO_BUSY
        .ifdef SCORE_EE_BUSY_ADDRESS
        .ifdef SCORE_EE_BUSY_BYTE
        move.b  SCORE_EE_BUSY_ADDRESS,-(%sp)
        move.b  #1,SCORE_EE_BUSY_ADDRESS
        .else
        move.w  SCORE_EE_BUSY_ADDRESS,-(%sp)
        move.w  #1,SCORE_EE_BUSY_ADDRESS
        .endif
        .else
        move.b  SCORE_EE_BUSY_OFFSET(%a5),-(%sp)
        move.b  #1,SCORE_EE_BUSY_OFFSET(%a5)
        .endif
        .endif
        .endm

        .macro  score_record_exit
        .ifndef SCORE_EE_NO_BUSY
        .ifdef SCORE_EE_BUSY_ADDRESS
        .ifdef SCORE_EE_BUSY_BYTE
        move.b  (%sp)+,SCORE_EE_BUSY_ADDRESS
        .else
        move.w  (%sp)+,SCORE_EE_BUSY_ADDRESS
        .endif
        .else
        move.b  (%sp)+,SCORE_EE_BUSY_OFFSET(%a5)
        .endif
        .endif
        movem.l (%sp)+,%d0-%d7/%a0
        move.w  (%sp)+,%ccr
        rts
        .endm

/* Read a matching committed header. Return Z and the stored CRC in D5. */
score_record_check_header:
        move.w  #SCORE_RECORD_MARKER,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_RECORD_VALID,%d0
        bne.s   .record_header_done
        moveq   #SCORE_RECORD_BASE,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_RECORD_HEADER,%d0
        bne.s   .record_header_done
        addq.w  #1,%d4
        bsr     score_ee_read_word
        cmpi.w  #SCORE_PAYLOAD_WORDS*2,%d0
        bne.s   .record_header_done
        addq.w  #1,%d4
        bsr     score_ee_read_word
        move.w  %d0,%d5
        moveq   #0,%d1
.record_header_done:
        rts

score_record_crc_header:
        moveq   #-1,%d6
        move.w  #SCORE_RECORD_HEADER,%d0
        bsr.s   score_record_crc_word
        move.w  #SCORE_PAYLOAD_WORDS*2,%d0
/* Update CRC-16/CCITT-FALSE with D0.W, high byte first. */
score_record_crc_word:
        eor.w   %d0,%d6
        moveq   #15,%d2
.record_crc_bit:
        add.w   %d6,%d6
        bcc.s   .record_crc_next
        eori.w  #0x1021,%d6
.record_crc_next:
        dbra    %d2,.record_crc_bit
        rts

        .ifndef SCORE_RECORD_RESTORE_MAP
        .set    score_record_restore_address,score_record_address
        .endif

        .globl  score_serial_restore
score_serial_restore:
        score_record_enter
        bsr.s   score_record_check_header
        bne.s   .record_restore_done
        bsr.s   score_record_crc_header
        moveq   #SCORE_RECORD_PAYLOAD,%d4
        moveq   #0,%d3
        move.w  #SCORE_PAYLOAD_WORDS-1,%d7
.record_restore_validate:
        bsr     score_ee_read_word
        bsr     score_record_validate
        bne.s   .record_restore_done
        bsr.s   score_record_crc_word
        addq.w  #1,%d3
        addq.w  #1,%d4
        dbra    %d7,.record_restore_validate
        cmp.w   %d5,%d6
        bne.s   .record_restore_done

        moveq   #SCORE_RECORD_PAYLOAD,%d4
        moveq   #0,%d3
        move.w  #SCORE_PAYLOAD_WORDS-1,%d7
.record_restore_word:
        bsr     score_ee_read_word
        bsr     score_record_restore_address
        move.w  %d0,(%a0)
        addq.w  #1,%d3
        addq.w  #1,%d4
        dbra    %d7,.record_restore_word
.record_restore_done:
        score_record_exit

        .globl  score_serial_save
score_serial_save:
        score_record_enter
        bsr     score_record_crc_header
        moveq   #0,%d3
        move.w  #SCORE_PAYLOAD_WORDS-1,%d7
.record_save_validate:
        bsr     score_record_address
        move.w  (%a0),%d0
        bsr     score_record_validate
        bne     .record_save_done
        bsr     score_record_crc_word
        addq.w  #1,%d3
        dbra    %d7,.record_save_validate

        bsr     score_record_check_header
        bne.s   .record_write
        cmp.w   %d5,%d6
        bne.s   .record_write
        moveq   #SCORE_RECORD_PAYLOAD,%d4
        moveq   #0,%d3
        move.w  #SCORE_PAYLOAD_WORDS-1,%d7
.record_compare:
        bsr     score_record_address
        bsr     score_ee_read_word
        cmp.w   (%a0),%d0
        bne.s   .record_write
        addq.w  #1,%d3
        addq.w  #1,%d4
        dbra    %d7,.record_compare
        bra.s   .record_save_done

.record_write:
        bsr     score_ee_write_enable
        move.w  #SCORE_RECORD_MARKER,%d4
        moveq   #0,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne.s   .record_write_done
        moveq   #SCORE_RECORD_BASE,%d4
        move.w  #SCORE_RECORD_HEADER,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne.s   .record_write_done
        addq.w  #1,%d4
        move.w  #SCORE_PAYLOAD_WORDS*2,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne.s   .record_write_done
        addq.w  #1,%d4
        move.w  %d6,%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne.s   .record_write_done
        addq.w  #1,%d4
        moveq   #0,%d3
        move.w  #SCORE_PAYLOAD_WORDS-1,%d7
.record_write_payload:
        bsr     score_record_address
        move.w  (%a0),%d0
        bsr     score_ee_write_word
        tst.w   %d1
        bne.s   .record_write_done
        addq.w  #1,%d3
        addq.w  #1,%d4
        dbra    %d7,.record_write_payload

        move.w  #SCORE_RECORD_MARKER,%d4
        move.w  #SCORE_RECORD_VALID,%d0
        bsr     score_ee_write_word
.record_write_done:
        bsr     score_ee_write_disable
.record_save_done:
        score_record_exit
