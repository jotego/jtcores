/* D0 returns CRC-16/CCITT-FALSE over header and 1,912 padded payload bytes. */
        .globl  score_crc
score_crc:
        move.w  #0xffff,%d0
        lea     0(%a2),%a0
        moveq   #3,%d7
        bsr     score_crc_bytes
        lea     6(%a2),%a0
        move.w  #SCORE_PAYLOAD_SIZE-1,%d7
        bsr     score_crc_bytes
        rts

/* A0 points to data; D7 is the final byte index; D0 is the running CRC. */
score_crc_bytes:
.crc_byte:
        moveq   #0,%d1
        move.b  (%a0)+,%d1
        lsl.w   #8,%d1
        eor.w   %d1,%d0
        moveq   #7,%d2
.crc_bit:
        add.w   %d0,%d0
        bcc     .crc_no_poly
        eori.w  #0x1021,%d0
.crc_no_poly:
        dbra    %d2,.crc_bit
        dbra    %d7,.crc_byte
        rts
