.include "cores/ninja/half-rate/asm/hbarrel.s"

/* Heavy Barrel adaptive VBlank scheduler.
 * A nonzero cooldown selects the original three-VBlank update.
 * The decision for the next tick is made before its input read. */
.section .adaptive_wait,"ax"
.equ irq_count, 0xffff8014
.equ cooldown, 0xffff800f
.equ sprite_pending, 0xffff8010
.equ idle_samples, 1799

publish:
    movem.l %d1-%d2,-(%sp)
    btst    #7,0xffff8016.w
    bne.s   live_game
    move.b  #6,cooldown.w
    moveq   #2,%d1
    bra.s   wait_publish
live_game:
    moveq   #1,%d1
    tst.b   cooldown.w
    beq.s   wait_publish

    /* While on three VBlanks, see whether the second could have
     * been met. Require several comfortable ticks before speeding up. */
    moveq   #2,%d1
    move.w  #idle_samples,%d2
measure_slow:
    cmp.w   irq_count.w,%d1
    dbls    %d2,measure_slow
    tst.w   %d2
    bpl.s   slow_busy
    subq.b  #1,cooldown.w
    bra.s   wait_publish
slow_busy:
    move.b  #6,cooldown.w

wait_publish:
    cmp.w   irq_count.w,%d1
    bhi.s   wait_publish

    /* Original per-update MCU command and sprite publication flag. */
    move.w  #0xa800,%d0
    tst.w   0xffff91c8.w
    bmi.s   send_command
    move.w  0xffff91c8.w,%d0
    andi.w  #0xff,%d0
    ori.w   #0x600,%d0
send_command:
    move.w  %d0,0x30c016
    move.w  #255,sprite_pending.w
    cmpi.w  #1,%d1
    bne.s   wait_dma

    /* An IRQ that already passed, or very little idle time before
     * DMA, selects the slower cadence for the next tick. */
    cmpi.w  #2,irq_count.w
    bcc.s   fast_busy
    move.w  #idle_samples,%d2
measure_fast:
    tst.w   sprite_pending.w
    dbeq    %d2,measure_fast
    tst.w   %d2
    bmi.s   wait_dma
fast_busy:
    move.b  #6,cooldown.w

wait_dma:
    tst.w   sprite_pending.w
    bne.s   wait_dma
    movem.l (%sp)+,%d1-%d2
    jmp     0x130cc

/* Heavy Barrel, World. Replace clearing and reloading the same
 * 32-byte scratch record with one copy from the active object in A0. */
.section .adaptive_copy,"ax"
    lea     0xffff8734.w,%a1
    .rept 8
    move.l  (%a0)+,(%a1)+
    .endr
    jmp     0x10990

/* Movement and timers for the selected VBlank interval.
 * The current cadence is selected before the main game tick. */
.section .adaptive_clock,"ax"
.equ clock_fraction, 0xffff8007
.equ clock_edge, 0xffff800e

.global advance_clock
advance_clock:
    move.b  #1,clock_edge.w
    tst.b   cooldown.w
    bne.s   2f
    addq.b  #2,clock_fraction.w
    cmpi.b  #3,clock_fraction.w
    bcc.s   1f
    clr.b   clock_edge.w
    bra.s   2f
1:
    subq.b  #3,clock_fraction.w
2:
    jmp     0x12d40

.macro select_table name, reg, fast, slow
.global \name
\name:
    lea     \fast,%\reg
    tst.b   cooldown.w
    beq.s   1f
    lea     \slow(%pc),%\reg
1:
    rts
.endm
select_table walk_table,a0,0x2208,stock_walk
select_table scroll_table,a1,0x3740,stock_scroll
select_table enemy_table,a0,0x775c,stock_enemy

.section .adaptive_camera,"ax"
.macro camera_limit name, next
.global \name
\name:
    move.l  #0x15555,%d4
    tst.b   cooldown.w
    beq.s   1f
    move.l  #0x20000,%d4
1:
    sub.l   %d3,%d2
    bne.s   2f
    jmp     0x340c
2:
    bmi.s   3f
    cmp.l   %d4,%d2
    bcs.s   4f
    add.l   %d4,%d3
    bra.s   5f
3:
    neg.l   %d2
    cmp.l   %d4,%d2
    bcs.s   4f
    sub.l   %d4,%d3
5:
    move.l  %d3,%d0
4:
    jmp     \next
.endm
camera_limit camera_x,0x31e6
camera_limit camera_y,0x330a

.macro adaptive_camera_step name, op, coord, stock_instruction, a, b, next
.global \name
\name:
    \op     #1,\coord
    tst.b   cooldown.w
    bne.s   1f
    tst.b   clock_edge.w
    bne.s   2f
1:
    \op     #1,\coord
2:
    \stock_instruction \a,\b
    jmp     \next
.endm
adaptive_camera_step adaptive_camera_right,addq.w,%d0,addi.w,#128,%d1,0x3496
adaptive_camera_step adaptive_camera_left,subq.w,%d0,move.w,%d0,%d5,0x34d6
adaptive_camera_step adaptive_camera_down,addq.w,%d1,addi.w,#128,%d0,0x3532
adaptive_camera_step adaptive_camera_up,subq.w,%d1,move.w,%d1,%d5,0x3574

.global vertical_step
vertical_step:
    move.l  #0x15555,%d0
    tst.b   cooldown.w
    beq.s   1f
    move.l  #0x20000,%d0
1:
    btst    #0,11(%a6)
    beq.s   2f
    neg.l   %d0
2:
    add.l   6(%a6),%d0
    move.l  %d0,6(%a6)
    swap    %d0
    jmp     0x756e

.section .adaptive_clock,"ax"
.macro segment_clock name, next
.global \name
\name:
    tst.b   clock_edge.w
    beq.s   1f
    subq.w  #1,20(%a6)
    jsr     0x77dc
1:
    jmp     \next
.endm
segment_clock segment_7440,0x744a
segment_clock segment_81e0,0x81e8
segment_clock segment_8472,0x847a
segment_clock segment_8726,0x872e

.global walk_animation
walk_animation:
    tst.b   clock_edge.w
    bne.s   1f
    jmp     0x7464
1:
    addq.b  #1,47(%a6)
    cmpi.b  #2,47(%a6)
    jmp     0x7454

.global stage_end_clock
stage_end_clock:
    tst.b   clock_edge.w
    bne.s   1f
    jmp     0x1d72
1:
    addq.w  #1,0xffffbe70.w
    cmpi.w  #60,0xffffbe70.w
    jmp     0x1d6a

.global reinforcements_clock
reinforcements_clock:
    tst.b   clock_edge.w
    bne.s   1f
    jmp     0x9e4e
1:
    addq.w  #1,0xffffbe6a.w
    cmpi.w  #960,0xffffbe6a.w
    jmp     0x9e28

.section .adaptive_shots,"ax"
/* Unsigned 8.8 speed in stock units, truncated to the stored precision. */
.macro scaled_velocity reg
    tst.b   cooldown.w
    bne.s   1f
    mulu.w  #43691,%\reg
    swap    %\reg
1:
.endm

/* Preserve the attribute byte that shares each 16.8 position. */
.macro projectile_move name, op, pos, vel, negative=0
.global \name
\name:
    move.b  \pos+3(%a0),%d2
    move.l  \pos(%a0),%d0
    moveq   #0,%d1
    move.w  \vel(%a0),%d1
.if \negative
    neg.w   %d1
.endif
    scaled_velocity d1
    andi.l  #0xffff,%d1
    lsl.l   #8,%d1
    \op     %d1,%d0
    move.l  %d0,\pos(%a0)
    move.b  %d2,\pos+3(%a0)
    rts
.endm
projectile_move projectile_right,add.l,4,16
projectile_move projectile_left,sub.l,4,16
projectile_move projectile_down,add.l,8,18
projectile_move projectile_up,sub.l,8,18
.section .adaptive_radial,"ax"
projectile_move radial_right,add.l,2,10
projectile_move radial_left,sub.l,2,10,1
projectile_move radial_down,add.l,6,12
projectile_move radial_up,sub.l,6,12,1

.section .adaptive_distance,"ax"
.global projectile_distance
projectile_distance:
    lea     0xffff8734.w,%a0
    btst    #5,13(%a0)
    beq.s   1f
    move.w  16(%a0),%d0
    bra.s   2f
1:
    move.w  18(%a0),%d0
2:
    scaled_velocity d0
    add.w   %d0,20(%a0)
    rts

.section .adaptive_radial,"ax"
.global grenade
grenade:
    move.w  48(%a0),%d0
    scaled_velocity d0
    add.w   %d0,40(%a0)
    move.w  50(%a0),%d0
    scaled_velocity d0
    add.w   %d0,42(%a0)
    rts

.section .adaptive_distance,"ax"
.global projectile_distance_x
projectile_distance_x:
    move.w  16(%a0),%d0
    scaled_velocity d0
    add.w   %d0,20(%a0)
    jmp     0x10f1e

.global projectile_distance_y
projectile_distance_y:
    move.w  18(%a0),%d0
    scaled_velocity d0
    add.w   %d0,20(%a0)
    jmp     0x10f1e

.section .adaptive_tables,"a"
stock_walk:
.word 0x0700,0x0066,0x0099,0x00cc,0x0100,0x0133,0x0200,0x0199
.word 0x01cc,0x0033,0x0233,0x0266,0x0299,0x02cc,0x0300,0x0333
stock_scroll:
.word 0x01cc,0x0066,0x0099,0x00cc,0x0100,0x0133,0x0166,0x0199
.word 0x0033,0x0200,0x0233,0x0266,0x0299,0x02cc,0x0300,0x0333
stock_enemy:
.word 0,-16384,4096,-16384
.word 8192,-16384,12288,-16384
.word 16384,-16384,16384,-12288
.word 16384,-8192,16384,-4096
.word 16384,0,16384,4096
.word 16384,8192,16384,12288
.word 16384,16384,12288,16384
.word 8192,16384,4096,16384
.word 0,16384,-4096,16384
.word -8192,16384,-12288,16384
.word -16384,16384,-16384,12288
.word -16384,8192,-16384,4096
.word -16384,0,-16384,-4096
.word -16384,-8192,-16384,-12288
.word -16384,-16384,-12288,-16384
.word -8192,-16384,-4096,-16384
