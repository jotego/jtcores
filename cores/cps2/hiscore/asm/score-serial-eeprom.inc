/* SSF2T 93C86 x16 serial word primitives.
 *
 * The profile patches the stock command emitter at $88C8 to transmit a zero
 * primer plus the standard 13-bit Microwire header. It also widens the stock
 * settings opcodes (whose address masks stay 0x003F). These helpers address
 * the score extension directly and do not touch the native settings range.
 *
 * score_ee_read_word:  D4 = 10-bit word address; returns byte-swapped D0.W.
 * score_ee_write_word: D4 = word address, D0.W = canonical file word;
 *                     returns D1=0 on success, D1=1 on stock wait timeout.
 * score_ee_write_enable / _disable bracket a multi-word write batch.
 * The 16-bit .nvm image stores the low byte of each physical word first;
 * helpers exchange bytes at the serial boundary when converting big-endian
 * score bytes to and from the little-endian host dump.
 */
        .equ    SCORE_EE_READ_BASE,           0x1800
        .equ    SCORE_EE_WRITE_BASE,          0x1400
        .equ    SCORE_EE_ERASE_BASE,          0x1c00
        .equ    SCORE_EE_EWEN,                 0x1300
        .equ    SCORE_EE_EWDS,                 0x1000
        .equ    SCORE_EE_PORT_IN,              0x00804020
        .ifndef SCORE_EE_STOCK_FRAME
        .equ    SCORE_EE_STOCK_FRAME,          0x000088c8
        .endif
        .ifndef SCORE_EE_STOCK_CLOCK
        .equ    SCORE_EE_STOCK_CLOCK,          0x000088f6
        .endif
        .ifndef SCORE_EE_STOCK_OUTPUT
        .equ    SCORE_EE_STOCK_OUTPUT,          0x00008908
        .endif
        .ifndef SCORE_EE_STOCK_WAIT
        .equ    SCORE_EE_STOCK_WAIT,            0x00008892
        .endif
        .ifndef SCORE_EE_BUSY_OFFSET
        .equ    SCORE_EE_BUSY_OFFSET,           0x0354
        .endif

        .ifndef SCORE_EE_NATIVE_TAIL_CLOCKS
        .equ    SCORE_EE_NATIVE_TAIL_CLOCKS,   0
        .endif
        .ifndef SCORE_EE_CS_CLEAR_MASK
        .equ    SCORE_EE_CS_CLEAR_MASK,        0xbfff
        .endif
        .ifndef SCORE_EE_DI_SET_MASK
        .equ    SCORE_EE_DI_SET_MASK,          0x1000
        .endif
        .ifndef SCORE_EE_DI_CLEAR_MASK
        .equ    SCORE_EE_DI_CLEAR_MASK,        0xefff
        .endif

/* Some games clock both sides of chip deselection before polling ready. */
        .macro  score_ee_tail_clock
        .if SCORE_EE_NATIVE_TAIL_CLOCKS
        jsr     SCORE_EE_STOCK_CLOCK
        .endif
        .endm

        .globl  score_ee_read_word
        .globl  score_serial_backend
        .set    score_serial_backend, score_ee_read_word
score_ee_read_word:
        movem.l %d1-%d4,-(%sp)
        moveq   #0,%d2
        move.w  %d4,%d1
        andi.w  #0x03ff,%d1
        ori.w   #SCORE_EE_READ_BASE,%d1
        move.w  %d1,%d4
        jsr     SCORE_EE_STOCK_FRAME
        moveq   #0,%d0
        moveq   #15,%d3
.score_ee_read_bits:
        jsr     SCORE_EE_STOCK_CLOCK
        move.w  SCORE_EE_PORT_IN,%d1
        lsl.w   #1,%d0
        andi.w  #1,%d1
        add.w   %d1,%d0
        dbra    %d3,.score_ee_read_bits
        score_ee_tail_clock
        andi.w  #SCORE_EE_CS_CLEAR_MASK,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        score_ee_tail_clock
        ror.w   #8,%d0
        movem.l (%sp)+,%d1-%d4
        rts

        .globl  score_ee_write_enable
score_ee_write_enable:
        movem.l %d2/%d4,-(%sp)
        moveq   #0,%d2
        move.w  #SCORE_EE_EWEN,%d4
        jsr     SCORE_EE_STOCK_FRAME
        andi.w  #SCORE_EE_CS_CLEAR_MASK,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        score_ee_tail_clock
        movem.l (%sp)+,%d2/%d4
        rts

        .globl  score_ee_write_disable
score_ee_write_disable:
        movem.l %d2/%d4,-(%sp)
        moveq   #0,%d2
        move.w  #SCORE_EE_EWDS,%d4
        jsr     SCORE_EE_STOCK_FRAME
        andi.w  #SCORE_EE_CS_CLEAR_MASK,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        score_ee_tail_clock
        movem.l (%sp)+,%d2/%d4
        rts

        .globl  score_ee_write_word
score_ee_write_word:
        movem.l %d0/%d2-%d5/%a0,-(%sp)
        move.w  %d0,%d5
        ror.w   #8,%d5
        moveq   #0,%d2
        move.w  %d4,%d1
        ori.w   #SCORE_EE_ERASE_BASE,%d1
        move.w  %d1,%d4
        jsr     SCORE_EE_STOCK_FRAME
        score_ee_tail_clock
        andi.w  #SCORE_EE_CS_CLEAR_MASK,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        score_ee_tail_clock
        jsr     SCORE_EE_STOCK_WAIT
        tst.w   %d1
        bne     .score_ee_write_error

        moveq   #0,%d2
        move.w  %d4,%d1
        andi.w  #0x03ff,%d1
        ori.w   #SCORE_EE_WRITE_BASE,%d1
        move.w  %d1,%d4
        jsr     SCORE_EE_STOCK_FRAME
        move.w  %d5,%d1
        moveq   #15,%d3
.score_ee_write_bits:
        add.w   %d1,%d1
        bcc     .score_ee_write_zero
        ori.w   #SCORE_EE_DI_SET_MASK,%d2
        bra     .score_ee_write_clock
.score_ee_write_zero:
        andi.w  #SCORE_EE_DI_CLEAR_MASK,%d2
.score_ee_write_clock:
        jsr     SCORE_EE_STOCK_OUTPUT
        jsr     SCORE_EE_STOCK_CLOCK
        dbra    %d3,.score_ee_write_bits
        andi.w  #SCORE_EE_CS_CLEAR_MASK,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        score_ee_tail_clock
        score_ee_tail_clock
        jsr     SCORE_EE_STOCK_WAIT
        tst.w   %d1
        bne     .score_ee_write_error
        moveq   #0,%d1
        movem.l (%sp)+,%d0/%d2-%d5/%a0
        rts
.score_ee_write_error:
        moveq   #1,%d1
        andi.w  #SCORE_EE_CS_CLEAR_MASK,%d2
        jsr     SCORE_EE_STOCK_OUTPUT
        movem.l (%sp)+,%d0/%d2-%d5/%a0
        rts
