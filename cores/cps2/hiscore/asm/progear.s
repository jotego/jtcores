/* Progear USA 010117: persist the native score arrays and independent best. */
        .equ    SCORE_PROFILE_ID,       35
        .equ    SCORE_PAYLOAD_WORDS,    47
        .equ    SCORE_RAM,              0x00ff3e32
        .equ    SCORE_NAME_RAM,         0x00ff3e46
        .equ    SCORE_META1_RAM,        0x00ff3e8c
        .equ    SCORE_META2_RAM,        0x00ff3e96
        .equ    SCORE_META3_RAM,        0x00ff3eaa
        .equ    SCORE_BEST_RAM,         0x00ff3dce
        .equ    SCORE_EE_STOCK_FRAME,   0x00011e32
        .equ    SCORE_EE_STOCK_CLOCK,   0x00011e5a
        .equ    SCORE_EE_STOCK_OUTPUT,  0x00011e64
        .equ    SCORE_EE_STOCK_WAIT,    progear_ee_wait
        .equ    SCORE_EE_BUSY_ADDRESS,  0x00ff285f
        .equ    SCORE_EE_BUSY_BYTE,     1
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1
        .equ    SCORE_EE_CS_CLEAR_MASK, 0xbfff
        .equ    SCORE_EE_DI_SET_MASK,   0x1000
        .equ    SCORE_EE_DI_CLEAR_MASK, 0xefff

/* The stock wait routine returns success/failure in D0.W; the shared serial
 * writer uses D1.W for the result. Stock clears CS on success. */
progear_ee_wait:
        jsr     0x00011dfe
        move.w  %d0,%d1
        rts

/* Payload map: 5 packed BCD scores, 5 three-glyph names, 20 native metadata
 * words, and the separate packed BCD best score. */
score_record_address:
        move.w  %d3,%d1
        cmpi.w  #10,%d1
        bcs.s   .progear_scores
        cmpi.w  #25,%d1
        bcs.s   .progear_names
        cmpi.w  #30,%d1
        bcs.s   .progear_validate_meta1
        cmpi.w  #40,%d1
        bcs.s   .progear_validate_meta2
        cmpi.w  #45,%d1
        bcs.s   .progear_validate_meta3
        subi.w  #45,%d1
        lea     SCORE_BEST_RAM,%a0
        bra.s   .progear_addr_add
.progear_scores:
        lea     SCORE_RAM,%a0
        bra.s   .progear_addr_add
.progear_names:
        subi.w  #10,%d1
        lea     SCORE_NAME_RAM,%a0
        bra.s   .progear_addr_add
.progear_validate_meta1:
        subi.w  #25,%d1
        lea     SCORE_META1_RAM,%a0
        bra.s   .progear_addr_add
.progear_validate_meta2:
        subi.w  #30,%d1
        lea     SCORE_META2_RAM,%a0
        bra.s   .progear_addr_add
.progear_validate_meta3:
        subi.w  #40,%d1
        lea     SCORE_META3_RAM,%a0
.progear_addr_add:
        add.w   %d1,%d1
        adda.w  %d1,%a0
        rts

/* Scores and best use all eight packed-BCD digits. Native initials are the
 * 27 exact 0x6790..0x679D/0x67A0..0x67AC glyph words in the editor table.
 * Validate metadata indexes against their stock render-table bounds. */
score_record_validate:
        cmpi.w  #10,%d3
        bcs.s   .progear_bcd
        cmpi.w  #25,%d3
        bcs.s   .progear_glyph
        cmpi.w  #30,%d3
        bcs.s   .progear_meta1
        cmpi.w  #40,%d3
        bcs.s   .progear_meta2
        cmpi.w  #45,%d3
        bcs.s   .progear_meta3
        bra.s   .progear_bcd
.progear_meta1:
        /* Display indexes a 16-word table by byte offset. */
        cmpi.w  #30,%d0
        bhi.s   .progear_invalid
        btst    #0,%d0
        bne.s   .progear_invalid
        moveq   #0,%d1
        rts
.progear_meta2:
        /* Native producer builds four-byte table offsets (0..20). */
        cmpi.w  #20,%d0
        bhi.s   .progear_invalid
        move.w  %d0,%d1
        andi.w  #3,%d1
        bne.s   .progear_invalid
        moveq   #0,%d1
        rts
.progear_meta3:
        /* The renderer masks this native selector to a 16-byte table. */
        cmpi.w  #15,%d0
        bhi.s   .progear_invalid
        moveq   #0,%d1
        rts
.progear_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .progear_invalid
        cmpi.w  #0x9090,%d1
        bhi.s   .progear_invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .progear_invalid
        cmpi.w  #0x0909,%d1
        bhi.s   .progear_invalid
        moveq   #0,%d1
        rts
.progear_glyph:
        move.w  %d0,%d1
        andi.w  #0xff00,%d1
        cmpi.w  #0x6700,%d1
        bne.s   .progear_invalid
        move.w  %d0,%d1
        andi.w  #0x00ff,%d1
        cmpi.b  #0x90,%d1
        bcs.s   .progear_invalid
        cmpi.b  #0x9d,%d1
        bls.s   .progear_valid
        cmpi.b  #0xa0,%d1
        bcs.s   .progear_invalid
        cmpi.b  #0xac,%d1
        bhi.s   .progear_invalid
.progear_valid:
        moveq   #0,%d1
        rts
.progear_invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"

/* Replace the last initializer word with its stock equivalent, validated
 * serial restore, then return at the original initializer's RTS. */
        .globl  progear_restore_entry
        .globl  score_serial_defaults
        .set    score_serial_defaults,progear_restore_entry
progear_restore_entry:
        move.l  %a0,-(%sp)
        lea     0x00ff398c,%a0
        move.w  #0x0498,(%a0)
        movea.l (%sp)+,%a0
        bsr     score_serial_restore
        jmp     0x0004d3e2

/* Preserve DBF's normal loop and terminal D5, then save only if all five
 * finalized rows have replaced both native pending-name sentinels. */
        .globl  progear_completion_exit
progear_completion_exit:
        dbf     %d5,.progear_continue
        movem.l %d0-%d1/%a0,-(%sp)
        move.w  %sr,-(%sp)
        lea     SCORE_NAME_RAM,%a0
        moveq   #4,%d1
.progear_pending_check:
        move.w  (%a0),%d0
        cmpi.w  #0x00fe,%d0
        beq.s   .progear_skip_save
        cmpi.w  #0x00ff,%d0
        beq.s   .progear_skip_save
        adda.w  #6,%a0
        dbf     %d1,.progear_pending_check
        bsr     score_serial_save
.progear_skip_save:
        move.w  (%sp)+,%ccr
        movem.l (%sp)+,%d0-%d1/%a0
        rts
.progear_continue:
        jmp     0x00075b3c
