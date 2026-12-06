/* Marvel Super Heroes, Europe 951024. */
        .equ    SCORE_PROFILE_ID,       16
        .equ    SCORE_RAM,              0x00ff2720
        .equ    SCORE_BANK_WORDS,       25
        .equ    SCORE_TIME_WORDS,       30
        .equ    SCORE_PAYLOAD_WORDS,    2*SCORE_BANK_WORDS+SCORE_TIME_WORDS
        .equ    SCORE_EE_STOCK_FRAME,   0x08f230
        .equ    SCORE_EE_STOCK_CLOCK,   0x08f258
        .equ    SCORE_EE_STOCK_OUTPUT,  0x08f262
        .equ    SCORE_EE_STOCK_WAIT,    msh_wait
        .equ    SCORE_EE_BUSY_OFFSET,   0x7a13
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS, 1

/* Restore after the native initializer has copied all three ranking banks. */
        .globl  msh_restore_entry
msh_restore_entry:
        bsr     score_serial_defaults
        bsr     score_serial_restore
        rts

score_serial_defaults:
        lea     0x0008c494,%a0
        lea     -0x58e0(%a5),%a1
        jsr     0x0008beee
        rts

/* The dispatcher has processed score, streak, and time before this exit. */
        .globl  msh_completion_entry
msh_completion_entry:
        move.w  #1,%ccr
        bsr     score_serial_save
        rts

msh_wait:
        jsr     0x0008f1fc
        move.w  %d0,%d1
        rts

/* All sixteen native rows, including the sixth time row, are contiguous. */
score_record_address:
        move.w  %d3,%d1
        add.w   %d1,%d1
        lea     SCORE_RAM,%a0
        adda.w  %d1,%a0
        rts

/* D3 indexes the payload word. Preserve D0 and return Z for valid fields. */
score_record_validate:
        move.l  %d3,%d1
        divu.w  #5,%d1
        swap    %d1
        tst.w   %d1
        beq.s   .result_high
        cmpi.w  #2,%d1
        bcs.s   .result_low
        beq.s   .metadata
        cmpi.w  #3,%d1
        beq.s   .first_glyphs

        /* The native row shift can copy an opaque trailing byte. */
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #29,%d1
        bhi.s   .invalid
        bra.s   .valid

.first_glyphs:
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #29,%d1
        bhi.s   .invalid
        cmpi.b  #29,%d0
        bhi.s   .invalid
        bra.s   .valid

.metadata:
        /* Both fields directly index native word tables as byte offsets. */
        move.w  %d0,%d1
        andi.w  #0x0101,%d1
        bne.s   .invalid
        cmpi.b  #4,%d0
        bhi.s   .invalid
        move.w  %d0,%d1
        lsr.w   #8,%d1
        cmpi.w  #24,%d1
        bhi.s   .invalid
.valid:
        moveq   #0,%d1
        rts
.invalid:
        moveq   #1,%d1
        rts

.result_high:
        cmpi.w  #SCORE_BANK_WORDS,%d3
        bcc.s   .streak_or_time
        cmpi.w  #0x0fff,%d0
        bhi.s   .invalid
        bra.s   .packed_bcd
.streak_or_time:
        cmpi.w  #2*SCORE_BANK_WORDS,%d3
        bcs.s   .packed_bcd
        /* The native finalizer drops hours; the remaining minutes are 0–59. */
        cmpi.w  #0x0059,%d0
        bhi.s   .invalid
        bra.s   .packed_bcd

.result_low:
        cmpi.w  #SCORE_BANK_WORDS,%d3
        bcs.s   .packed_bcd
        cmpi.w  #2*SCORE_BANK_WORDS,%d3
        bcc.s   .time_seconds
        tst.w   %d0
        bne.s   .invalid
        bra.s   .valid
.time_seconds:
        cmpi.w  #0x59ff,%d0
        bhi.s   .invalid
        /* The bitmap matches the 60 reachable entries at stock $0784FA. */
        cmpi.b  #0x87,%d0
        bhi.s   .invalid
        moveq   #0,%d2
        move.b  %d0,%d2
        move.l  #0x0292012b,%d1
        cmpi.w  #0x20,%d2
        bcs.s   .fraction_bit
        move.l  #0x036d02ed,%d1
        cmpi.w  #0x40,%d2
        bcs.s   .fraction_bit
        move.l  #0x02f30377,%d1
        cmpi.w  #0x60,%d2
        bcs.s   .fraction_bit
        move.l  #0x03b503ef,%d1
        cmpi.w  #0x80,%d2
        bcs.s   .fraction_bit
        move.l  #0x000000bb,%d1
.fraction_bit:
        btst    %d2,%d1
        beq.s   .invalid

.packed_bcd:
        move.w  %d0,%d1
        andi.w  #0xf0f0,%d1
        cmpi.b  #0x90,%d1
        bhi.w   .invalid
        cmpi.w  #0x9090,%d1
        bhi.w   .invalid
        move.w  %d0,%d1
        andi.w  #0x0f0f,%d1
        cmpi.b  #9,%d1
        bhi.w   .invalid
        cmpi.w  #0x0909,%d1
        bhi.w   .invalid
        bra.w   .valid

        .include "cores/cps2/hiscore/asm/score-serial-record.inc"
        .include "cores/cps2/hiscore/asm/score-serial-eeprom.inc"
