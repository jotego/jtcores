/* Heavy Barrel (World), 68000. Install at CPU address 0x18e00.
 * Skip five collision records as a group when their active bits are clear.
 * Within active groups, keep the game's original first-match order.
 */
.text
.global scan_objects, scan_projectiles

.macro scan base, count, check_hit, stock_hit, split=0
    movem.l %d4-%d5,-(%sp)
    moveq   #0,%d4
    lea     \base\().w,%a0
.Lgroup\@:
    move.b  (%a0),%d7
    or.b    24(%a0),%d7
    or.b    48(%a0),%d7
    or.b    72(%a0),%d7
    or.b    96(%a0),%d7
    bmi.s   .Lactive\@
    lea     120(%a0),%a0
    addq.b  #5,%d4
    bra.s   .Lboundary\@
.Lactive\@:
    moveq   #4,%d5
.Lrecord\@:
    tst.b   (%a0)
    bpl.s   .Lnext\@
    jsr     \check_hit
    btst    #0,%d7
    bne.s   .Lhit\@
.Lnext\@:
    lea     24(%a0),%a0
    addq.b  #1,%d4
    dbf     %d5,.Lrecord\@
.Lboundary\@:
.if \split
    cmpi.b  #\split,%d4
    bne.s   .Lend_check\@
    lea     16(%a0),%a0
.Lend_check\@:
.endif
    cmpi.b  #\count,%d4
    bne.s   .Lgroup\@
    move.w  %d4,0xffff923a.w
    movem.l (%sp)+,%d4-%d5
    moveq   #0,%d7
    rts
.Lhit\@:
    move.w  %d4,0xffff923a.w
    movem.l (%sp)+,%d4-%d5
    jmp     \stock_hit
.endm

scan_objects:
    scan 0xffff8754,45,0x10276,0x10234

.org 0x70
scan_projectiles:
    scan 0xffff8b94,20,0x1034e,0x10312,10

/* Heavy Barrel (World), 68000. Install at CPU address 0x19000. */
.section .obstacle,"ax"
.global scan_obstacles
scan_obstacles:
    btst    #7,13(%a0)
    bne.s   3f
    move.l  %a2,-(%sp)
    moveq   #0,%d7
    lea     0x5b9a.w,%a2
1:
    movea.l (%a2)+,%a1
    tst.b   (%a1)
    bpl.s   2f
    cmpi.b  #1,1(%a1)
    beq.s   4f
2:
    addq.b  #4,%d7
    cmpi.b  #76,%d7
    bcs.s   1b
    movea.l (%sp)+,%a2
3:
    rts
4:
    movea.l (%sp)+,%a2
    jmp     0x113bc

.section .retime,"ax"

/* D0 contains the stock segment duration in its low word. In the
 * half-rate variant it takes three ticks to cover two original steps. */
extend_segment:
    move.l  %d2,-(%sp)
    moveq   #0,%d2
    move.w  %d0,%d2
    addq.l  #1,%d2
    lsr.l   #1,%d2
    add.w   %d0,%d2
    bcc.s   1f
    moveq   #-1,%d2
1:
    move.w  %d2,20(%a6)
    move.l  (%sp)+,%d2
    addq.b  #1,17(%a6)
    rts

.org 0x40
vertical_actor_step:
    move.l  #0x15555,%d0
    btst    #0,11(%a6)
    beq.s   1f
    neg.l   %d0
1:
    add.l   6(%a6),%d0
    move.l  %d0,6(%a6)
    swap    %d0
    jmp     0x756e

.section .timers,"ax"

/* Unused byte in the original work RAM. The startup RAM clear sets it
 * to zero. Players and enemies share the same two steps per three ticks. */
.equ timer_phase, 0xffff800e
advance_timer_phase:
    addq.b  #1,timer_phase.w
    cmpi.b  #3,timer_phase.w
    bcs.s   1f
    clr.b   timer_phase.w
1:
    jmp     0x1c8c

.org 0x20
player_walk_pose:
    tst.b   timer_phase.w
    beq.s   1f
    subq.b  #1,59(%a3)
    bgt.s   1f
    jmp     0x228a
1:
    jmp     0x22ac

.org 0x40
player_invulnerability:
    tst.b   timer_phase.w
    beq.s   1f
    addq.w  #1,62(%a3)
    cmpi.w  #45,62(%a3)
    jmp     0x22e4
1:
    jmp     0x22f2

.org 0x60
enemy_exit_animation:
    tst.b   timer_phase.w
    beq.s   1f
    addq.b  #1,36(%a6)
    and.b   %d2,36(%a6)
    jmp     0x7422
1:
    jmp     0x7432

.org 0x80
enemy_attack_animation:
    tst.b   timer_phase.w
    beq.s   1f
    addq.b  #1,35(%a6)
    andi.b  #3,35(%a6)
    jmp     0x72c0
1:
    jmp     0x7328

.org 0xa0
enemy_pause:
    tst.b   timer_phase.w
    beq.s   1f
    addq.b  #1,31(%a6)
    andi.b  #31,31(%a6)
    jmp     0x74ba
1:
    jmp     0x74c6

.org 0xc0
idle_spawn_timer:
    tst.b   timer_phase.w
    beq.s   1f
    addq.b  #1,0xffffbe6c.w
    andi.b  #15,0xffffbe6c.w
    jmp     0x9e84
1:
    jmp     0x9e9e

.section .shots,"ax"

/* Stored projectile velocities are 8.8. The original applies a
 * multiplier of 16 to each quotient. Multiply by 16 * 2/3 while
 * keeping the extra precision until the final shift. */
.macro projectile_speed
    mulu.w  #2731,%d1
    mulu.w  #2731,%d2
    lsr.l   #8,%d1
    lsr.l   #8,%d2
.endm

bullet_speed:
    projectile_speed
    jmp     0x4a66

.org 0x40
grenade_speed:
    projectile_speed
    move.w  %d1,48(%a0)
    jmp     0x505a

/* Enemy shot collision is evaluated each tick. Hold age on the
 * intermediate tick so shorter-lived shots cover the original distance. */
.org 0x80
enemy_shot_age:
    tst.b   timer_phase.w
    beq.s   1f
    addq.b  #1,15(%a0)
1:
    move.b  15(%a0),%d0
    jmp     0x12732

.org 0xa0
player_death_pose:
    tst.b   timer_phase.w
    beq.s   1f
    subq.b  #1,55(%a3)
    bcc.s   1f
    jmp     0x25f6
1:
    jmp     0x2600

.org 0xe0
enemy_shot_pose:
    tst.b   timer_phase.w
    beq.s   1f
    addq.b  #1,14(%a0)
1:
    move.b  14(%a0),%d2
    jmp     0x129ac

.section .camera,"ax"

/* The forced tile-transition path stores integer camera coordinates.
 * Steps of 2, 1, 1 cover four pixels in three ticks. */
.macro camera_step op, coord
    \op     #1,\coord
    tst.b   timer_phase.w
    bne.s   1f
    \op     #1,\coord
1:
.endm

camera_right:
    camera_step addq.w,%d0
    addi.w  #128,%d1
    jmp     0x3496

.org 0x20
camera_left:
    camera_step subq.w,%d0
    move.w  %d0,%d5
    jmp     0x34d6

.org 0x40
camera_down:
    camera_step addq.w,%d1
    addi.w  #128,%d0
    jmp     0x3532

.org 0x60
camera_up:
    camera_step subq.w,%d1
    move.w  %d1,%d5
    jmp     0x3574
