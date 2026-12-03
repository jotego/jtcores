/* X-Men: Children of the Atom, Europe 950331. */
        .equ    SCORE_PROFILE_ID,       18
        .equ    SCORE_RAM,              0x00ffec8e
        .equ    SCORE_COMPANION_RAM,    0x00ffecb6
        .equ    SCORE_BANK_WORDS,       10
        .equ    SCORE_PAYLOAD_WORDS,    2*SCORE_BANK_WORDS
        .equ    SCORE_EE_STOCK_FRAME,   0x086198
        .equ    SCORE_EE_STOCK_CLOCK,   0x0861c0
        .equ    SCORE_EE_STOCK_OUTPUT,  0x0861ca
        .equ    SCORE_EE_STOCK_WAIT,    xmcota_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x6c8d
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* The two native default arrays are complete before restoring a record. */
        .globl  xmcota_restore_entry
xmcota_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

score_serial_defaults:
        moveq   #0,%d0
        lea     0x6c8e(%a5),%a4
        jsr     0x0797e0
        rts

/* Keep the stock rank branch, then save after the native initials and stat. */
        .globl  xmcota_completion_entry
xmcota_completion_entry:
        jsr     0x079ca8
        cmpi.w  #6,%d6
        bcc.s   .completion_without_entry
        jsr     0x079856
        bsr     score_serial_save
        rts
.completion_without_entry:
        move.w  #1,%ccr
        rts

xmcota_wait:
        jsr     0x086164
        move.w  %d0,%d1
        rts

/* Map the file's two adjacent banks to the separate native RAM arrays. */
score_record_address:
        move.w  %d3,%d1
        lea     SCORE_RAM,%a0
        cmpi.w  #SCORE_BANK_WORDS,%d1
        bcs.s   .bank_address
        subi.w  #SCORE_BANK_WORDS,%d1
        lea     SCORE_COMPANION_RAM,%a0
.bank_address:
        add.w   %d1,%d1
        adda.w  %d1,%a0
        rts

/* D0 is the canonical file word. Leave it intact and return Z if valid. */
score_record_validate:
        cmpi.w  #SCORE_BANK_WORDS,%d3
        bcc.s   .companion_word
        btst    #0,%d3
        beq.s   .score_high_word
        /* Native awards leave the score units digit zero. */
        move.w  %d0,%d1
        andi.w  #0x000f,%d1
        bne.s   .invalid
        bra.s   .packed_bcd
.score_high_word:
        cmpi.w  #0x0fff,%d0
        bhi.s   .invalid
.packed_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.s   .invalid
        cmpi.w  #0x9090,%d1
        bhi.s   .invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.s   .invalid
        cmpi.w  #0x0909,%d1
        bhi.s   .invalid
        bra.s   .valid

.companion_word:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #29,%d1
        bhi.s   .invalid
        /* The low byte of every second word is the unsigned native stat. */
        btst    #0,%d3
        bne.s   .valid
        cmpi.b  #29,%d0
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
