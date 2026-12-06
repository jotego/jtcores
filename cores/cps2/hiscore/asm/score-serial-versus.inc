/* The two five-row rankings are adjacent in native RAM. */
        .equ    SCORE_VERSUS_BANK_WORDS, 25
        .equ    SCORE_PAYLOAD_WORDS, 2*SCORE_VERSUS_BANK_WORDS

/* D3 is the zero-based file word. Return its live RAM address in A0. */
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* D0 is the canonical file word. Preserve it and return Z for valid fields. */
score_record_validate:
        move.l  %d3,%d1
        cmpi.w  #SCORE_VERSUS_BANK_WORDS,%d1
        bcs.s   .versus_row_word
        subi.w  #SCORE_VERSUS_BANK_WORDS,%d1
.versus_row_word:
        divu.w  #5,%d1
        swap    %d1
        tst.w   %d1
        beq.s   .versus_score_high
        cmpi.w  #2,%d1
        bcs.s   .versus_score_low
        beq.s   .versus_character_and_mode
        cmpi.w  #3,%d1
        beq.s   .versus_first_glyphs

        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #43,%d1
        bhi.s   .versus_invalid
        .ifdef  SCORE_VERSUS_TWO_PORTRAITS
        cmpi.b  #46,%d0
        bhi.s   .versus_invalid
        btst    #0,%d0
        bne.s   .versus_invalid
        .else
        .ifndef SCORE_VERSUS_OPAQUE_FLAGS
        tst.b   %d0
        bne.s   .versus_invalid
        .endif
        .endif
        bra.s   .versus_valid

.versus_first_glyphs:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #43,%d1
        bhi.s   .versus_invalid
        cmpi.b  #43,%d0
        bhi.s   .versus_invalid
        bra.s   .versus_valid

.versus_character_and_mode:
        /* XMVSF copies this byte from player state. The rankings do not
         * interpret it or use it to index display data. */
        .ifndef SCORE_VERSUS_OPAQUE_FLAGS
        cmpi.b  #1,%d0
        bhi.s   .versus_invalid
        .endif
        move.w  %d0,%d1
        lsr.w   #8,%d1
        .ifdef  SCORE_VERSUS_TWO_PORTRAITS
        cmpi.w  #46,%d1
        bhi.s   .versus_invalid
        btst    #0,%d1
        bne.s   .versus_invalid
        .else
        .ifdef  SCORE_VERSUS_EVEN_CHARACTER
        cmpi.w  #SCORE_VERSUS_EVEN_CHARACTER,%d1
        bhi.s   .versus_invalid
        btst    #0,%d1
        bne.s   .versus_invalid
        .else
        cmpi.w  #37,%d1
        bhi.s   .versus_invalid
        .endif
        .endif
        bra.s   .versus_valid

.versus_score_high:
        cmpi.w  #SCORE_VERSUS_BANK_WORDS,%d3
        bcc.s   .versus_bcd
        cmpi.w  #0x0fff,%d0
        bhi.s   .versus_invalid
        bra.s   .versus_bcd

.versus_score_low:
        cmpi.w  #SCORE_VERSUS_BANK_WORDS,%d3
        bcs.s   .versus_bcd
        tst.w   %d0
        bne.s   .versus_invalid
        bra.s   .versus_valid

.versus_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .versus_invalid
        cmpi.w  #0x9090,%d1
        bhi.s   .versus_invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .versus_invalid
        cmpi.w  #0x0909,%d1
        bhi.s   .versus_invalid
.versus_valid:
        moveq   #0,%d1
        rts
.versus_invalid:
        moveq   #1,%d1
        rts

/* These stock ready routines report success in D0 instead of D1. */
score_versus_wait:
        jsr     SCORE_VERSUS_STOCK_WAIT
        move.w  %d0,%d1
        rts
