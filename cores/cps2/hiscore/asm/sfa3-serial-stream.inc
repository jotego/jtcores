/* SFA3 word-at-a-time native table codec.
 * D3 indexes the 947-word payload. get returns the canonical payload word in D0.
 * No image-sized buffer: packed rows are traversed with a rolling bit cursor.
 */
        .equ    SFA3_STREAM_FIXED_WORDS, 696
        .equ    SFA3_STREAM_WORDS,       947
        .equ    SFA3_STREAM_BITS,        4002

        .globl  sfa3_stream_get_word
sfa3_stream_get_word:
        cmpi.w  #SFA3_STREAM_FIXED_WORDS,%d3
        bcc     .stream_get_packed
        move.w  %d3,%d0
        andi.w  #1,%d0
        lsl.w   #1,%d0
        move.w  %d3,%d1
        andi.w  #2,%d1
        lsl.w   #2,%d1
        add.w   %d1,%d0
        move.w  %d3,%d2
        lsr.w   #2,%d2
        lsl.w   #4,%d2
        lea     SFA3_RAM,%a0
        adda.l  %d2,%a0
        adda.w  %d0,%a0
        moveq   #0,%d0
        move.w  (%a0),%d0
        rts

.stream_get_packed:
        move.w  %d3,%d5
        subi.w  #SFA3_STREAM_FIXED_WORDS,%d5
        lsl.w   #4,%d5
        moveq   #0,%d7
        moveq   #15,%d6
.stream_get_bit:
        cmpi.w  #SFA3_STREAM_BITS,%d5
        bcc     .stream_get_zero
        move.w  %d5,%d1
        divu.w  #23,%d1
        move.w  %d1,%d2           /* row */
        swap    %d1
        move.w  %d1,%d4           /* bit within row */
        lea     SFA3_RAM,%a0
        lsl.w   #4,%d2
        adda.w  %d2,%a0
        cmpi.w  #6,%d4
        bcs.s   .stream_get_glyph0
        cmpi.w  #12,%d4
        bcs.s   .stream_get_glyph1
        cmpi.w  #18,%d4
        bcs.s   .stream_get_glyph2
        moveq   #12,%d2
        moveq   #22,%d1
        sub.w   %d4,%d1
        bra.s   .stream_get_extract
.stream_get_glyph0:
        moveq   #4,%d2
        moveq   #5,%d1
        sub.w   %d4,%d1
        bra.s   .stream_get_extract
.stream_get_glyph1:
        moveq   #5,%d2
        subi.w  #6,%d4
        moveq   #5,%d1
        sub.w   %d4,%d1
        bra.s   .stream_get_extract
.stream_get_glyph2:
        moveq   #6,%d2
        subi.w  #12,%d4
        moveq   #5,%d1
        sub.w   %d4,%d1
.stream_get_extract:
        moveq   #0,%d4
        move.b  (%a0,%d2.w),%d4
        lsr.w   %d1,%d4
        andi.w  #1,%d4
        lsl.w   #1,%d7
        or.w    %d4,%d7
        bra.s   .stream_get_next
.stream_get_zero:
        lsl.w   #1,%d7
.stream_get_next:
        addq.w  #1,%d5
        dbra    %d6,.stream_get_bit
        move.w  %d7,%d0
        rts

/* D0.W and D3 are the serialized word and zero-based payload word index.
 * D4 accumulates a field, D5 counts its bits, D6 selects 6/6/6/5-bit field.
 * Initialize D4/D5/D6 to zero before the packed validation pass. Returns
 * D1=0 for valid, D1=1 for invalid. The callback never writes native RAM. */
        .globl  sfa3_stream_validate_word
sfa3_stream_validate_word:
        cmpi.w  #SFA3_STREAM_FIXED_WORDS,%d3
        bcc     .stream_validate_packed
        move.w  %d3,%d1
        andi.w  #3,%d1
        cmpi.w  #2,%d1
        beq.s   .stream_validate_metadata
        cmpi.w  #3,%d1
        beq.s   .stream_validate_selector
        move.w  %d0,%d2
        tst.w   %d1
        bne.s   .stream_validate_bcd_lower
        move.w  %d2,%d1
        andi.w  #0xf000,%d1
        bne    .stream_validate_bad
        andi.w  #0x0fff,%d2
        moveq   #2,%d1
        bra.s   .stream_validate_bcd_digit
.stream_validate_bcd_lower:
        moveq   #3,%d1
.stream_validate_bcd_digit:
        move.w  %d2,%d0
        andi.w  #0x000f,%d0
        cmpi.w  #9,%d0
        bhi    .stream_validate_bad
        lsr.w   #4,%d2
        dbra    %d1,.stream_validate_bcd_digit
        bra.s   .stream_validate_ok
.stream_validate_selector:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #0xff,%d1
        beq.s   .stream_validate_selector_ok
        cmpi.w  #1,%d1
        bhi    .stream_validate_bad
 .stream_validate_selector_ok:
        andi.w  #0x00ff,%d0
        cmpi.w  #99,%d0
        bhi    .stream_validate_bad
        bra.s   .stream_validate_ok
.stream_validate_metadata:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #31,%d1
        bhi    .stream_validate_bad
        cmpi.w  #18,%d1
        beq    .stream_validate_bad
        cmpi.w  #19,%d1
        beq    .stream_validate_bad
        cmpi.w  #20,%d1
        beq    .stream_validate_bad
        cmpi.w  #23,%d1
        beq    .stream_validate_bad
        andi.w  #0x00ff,%d0
        cmpi.w  #1,%d0
        bhi    .stream_validate_bad
.stream_validate_ok:
        moveq   #0,%d1
        rts
.stream_validate_packed:
        move.w  %d3,%d2
        subi.w  #SFA3_STREAM_FIXED_WORDS,%d2
        lsl.w   #4,%d2              /* absolute packed bit cursor */
        move.w  %d0,%d1
        moveq   #15,%d7
.stream_validate_bit:
        add.w   %d1,%d1             /* next serialized bit in carry */
        bcc.s   .stream_validate_bit_zero
        moveq   #1,%d0
        bra.s   .stream_validate_bit_ready
.stream_validate_bit_zero:
        moveq   #0,%d0
.stream_validate_bit_ready:
        cmpi.w  #SFA3_STREAM_BITS,%d2
        bcc.s   .stream_validate_pad
        lsl.w   #1,%d4
        or.w    %d0,%d4
        addq.b  #1,%d5
        cmpi.b  #3,%d6
        beq.s   .stream_validate_marker
        cmpi.b  #6,%d5
        bne.s   .stream_validate_next
        cmpi.w  #45,%d4
        bhi    .stream_validate_bad
        bra.s   .stream_validate_field_done
.stream_validate_marker:
        cmpi.b  #5,%d5
        bne.s   .stream_validate_next
        cmpi.w  #29,%d4
        bhi    .stream_validate_bad
.stream_validate_field_done:
        clr.w   %d4
        clr.b   %d5
        addq.b  #1,%d6
        cmpi.b  #4,%d6
        bne.s   .stream_validate_next
        clr.b   %d6
        bra.s   .stream_validate_next
.stream_validate_pad:
        tst.w   %d0
        bne    .stream_validate_bad
.stream_validate_next:
        addq.w  #1,%d2
        dbra    %d7,.stream_validate_bit
        moveq   #0,%d1
        rts
.stream_validate_bad:
        moveq   #1,%d1
        rts

/* Apply an already fully validated payload word. Fixed words are scattered
 * directly; packed bits are decoded one at a time into the native fields.
 * The native default initializer supplies reconstructed invariant bytes. */
        .globl  sfa3_stream_apply_word
sfa3_stream_apply_word:
        cmpi.w  #SFA3_STREAM_FIXED_WORDS,%d3
        bcc     .stream_apply_packed
        move.w  %d3,%d1
        andi.w  #1,%d1
        lsl.w   #1,%d1
        move.w  %d3,%d2
        andi.w  #2,%d2
        lsl.w   #2,%d2
        add.w   %d2,%d1
        move.w  %d3,%d2
        lsr.w   #2,%d2
        lsl.w   #4,%d2
        lea     SFA3_RAM,%a0
        adda.l  %d2,%a0
        adda.w  %d1,%a0
        move.w  %d0,(%a0)
        rts
.stream_apply_packed:
        move.w  %d3,%d5
        subi.w  #SFA3_STREAM_FIXED_WORDS,%d5
        lsl.w   #4,%d5
        moveq   #15,%d6
.stream_apply_bit:
        add.w   %d0,%d0             /* serialized MSB in carry */
        bcc.s   .stream_apply_bit_zero
        moveq   #1,%d7
        bra.s   .stream_apply_bit_ready
.stream_apply_bit_zero:
        moveq   #0,%d7
.stream_apply_bit_ready:
        cmpi.w  #SFA3_STREAM_BITS,%d5
        bcc     .stream_apply_next
        move.w  %d5,%d1
        divu.w  #23,%d1
        move.w  %d1,%d2            /* row */
        swap    %d1
        move.w  %d1,%d4            /* bit in row */
        lea     SFA3_RAM,%a0
        lsl.w   #4,%d2
        adda.w  %d2,%a0
        tst.w   %d4
        bne.s   .stream_apply_fields
        andi.b  #0x3f,4(%a0)
        andi.b  #0x3f,5(%a0)
        andi.b  #0x3f,6(%a0)
        move.b  #45,7(%a0)
        andi.b  #0x1f,12(%a0)
.stream_apply_fields:
        cmpi.w  #6,%d4
        bcs.s   .stream_apply_glyph0
        cmpi.w  #12,%d4
        bcs.s   .stream_apply_glyph1
        cmpi.w  #18,%d4
        bcs.s   .stream_apply_glyph2
        moveq   #12,%d2
        moveq   #22,%d1
        sub.w   %d4,%d1
        bra.s   .stream_apply_set
.stream_apply_glyph0:
        moveq   #4,%d2
        moveq   #5,%d1
        sub.w   %d4,%d1
        bra.s   .stream_apply_set
.stream_apply_glyph1:
        moveq   #5,%d2
        subi.w  #6,%d4
        moveq   #5,%d1
        sub.w   %d4,%d1
        bra.s   .stream_apply_set
.stream_apply_glyph2:
        moveq   #6,%d2
        subi.w  #12,%d4
        moveq   #5,%d1
        sub.w   %d4,%d1
.stream_apply_set:
        moveq   #0,%d4
        move.b  (%a0,%d2.w),%d4
        tst.w   %d7
        beq.s   .stream_apply_clear
        bset    %d1,%d4
        bra.s   .stream_apply_store
.stream_apply_clear:
        bclr    %d1,%d4
.stream_apply_store:
        move.b  %d4,(%a0,%d2.w)
.stream_apply_next:
        addq.w  #1,%d5
        dbra    %d6,.stream_apply_bit
        rts
