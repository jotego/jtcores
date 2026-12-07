/* Alpha 2's two rankings and champion history use four native RAM ranges. */
        .equ    SCORE_PAYLOAD_WORDS,  ALPHA2_PAYLOAD_BYTES/2
        .equ    ALPHA2_CHAMPION,      0x00ffe02a
        .equ    ALPHA2_CHAMPION_WORD, 0x00ffe0ea
        .equ    ALPHA2_CHAMPION_BYTES,64

/* D3 is the zero-based file word. Return its live RAM address in A0. */
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     ALPHA2_TABLE1,%a0
        cmpi.w  #ALPHA2_TABLE_BYTES,%d1
        bcs.s   .alpha2_address
        subi.w  #ALPHA2_TABLE_BYTES,%d1
        lea     ALPHA2_TABLE2,%a0
        cmpi.w  #ALPHA2_TABLE_BYTES,%d1
        bcs.s   .alpha2_address
        subi.w  #ALPHA2_TABLE_BYTES,%d1
        lea     ALPHA2_CHAMPION,%a0
        cmpi.w  #ALPHA2_CHAMPION_BYTES,%d1
        bcs.s   .alpha2_address
        lea     ALPHA2_CHAMPION_WORD,%a0
        rts
.alpha2_address:
        adda.w  %d1,%a0
        rts

/* D0 is the canonical file word. Preserve it and return Z for valid fields. */
score_record_validate:
        cmpi.w  #ALPHA2_TABLE_BYTES,%d3
        bcc.s   .alpha2_valid
        move.w  %d3,%d1
        andi.w  #7,%d1
        cmpi.w  #2,%d1
        bcs.s   .alpha2_bcd
        cmpi.w  #4,%d1
        bcs.s   .alpha2_glyphs
        bne.s   .alpha2_valid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #ALPHA2_CHARACTER_MAX,%d1
        bhi.s   .alpha2_invalid
        moveq   #5,%d2
        bra.s   .alpha2_low_byte
.alpha2_glyphs:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        moveq   #45,%d2
        cmp.w   %d2,%d1
        bhi.s   .alpha2_invalid
.alpha2_low_byte:
        moveq   #0,%d1
        move.b  %d0,%d1
        cmp.w   %d2,%d1
        bhi.s   .alpha2_invalid
        bra.s   .alpha2_valid
.alpha2_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .alpha2_invalid
        cmpi.w  #0x9090,%d1
        bhi.s   .alpha2_invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .alpha2_invalid
        cmpi.w  #0x0909,%d1
        bhi.s   .alpha2_invalid
.alpha2_valid:
        moveq   #0,%d1
        rts
.alpha2_invalid:
        moveq   #1,%d1
        rts
