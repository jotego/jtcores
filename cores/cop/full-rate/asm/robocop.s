/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

.text
jump_gravity:
    /* Stored gravity G advances by 50 each half-tick. The launch term
     * has already been subtracted at half scale. Two steps with the
     * 3200 fixed-point correction reproduce the original +100 update
     * followed by a full-speed displacement. */
    asll    #7,%d2
    add.l   %d2,%d1
    addi.l  #3200,%d1
save_x:
    move.l  %d0,0xffb238
    jmp     0x18e60

forced_y:
    btst    #0,rate_state.w
    bne.s   1f
    asr.l   #1,%d1
1:
    add.l   0xffb23c,%d1
    bra.s   save_x

.org 0x40
.macro map_tile map_ptrs, tile_ptrs, vram
    move.w  %d0,%d2
    lsr.w   #8,%d2
    move.w  %d1,%d3
    lsr.w   #4,%d3
    andi.w  #0xfff0,%d3
    add.w   %d2,%d3

    /* Select the stage map, then the 16x16 tile within its map block. */
    moveq   #0,%d2
    move.b  0xffb218,%d2
    subq.b  #1,%d2
    lsl.w   #2,%d2
    lea     \map_ptrs,%a0
    movea.l (%a0,%d2.w),%a0
    moveq   #0,%d4
    move.b  (%a0,%d3.w),%d4
    beq.s   1f

    lea     \tile_ptrs,%a1
    movea.l (%a1,%d2.w),%a1
    subq.w  #1,%d4
    lsl.w   #8,%d4
    add.w   %d4,%d4
    move.w  %d0,%d5
    lsr.w   #4,%d5
    andi.w  #0x000f,%d5
    move.w  %d1,%d2
    andi.w  #0x00f0,%d2
    or.w    %d5,%d2
    add.w   %d2,%d2
    add.w   %d4,%d2
    move.w  (%a1,%d2.w),%d4
1:
    /* Byte address within the BAC06 map
     *   ((x >> 3) & 0x1e) | ((y & 0x1f0) << 1) | ((x & 0x100) << 2)
     * The old code computed the high column bit with a separate branch. */
    move.w  %d0,%d3
    lsr.w   #3,%d3
    andi.w  #0x001e,%d3
    move.w  %d1,%d2
    andi.w  #0x01f0,%d2
    add.w   %d2,%d2
    or.w    %d2,%d3
    move.w  %d0,%d2
    lsl.w   #2,%d2
    andi.w  #0x0400,%d2
    or.w    %d2,%d3
    lea     \vram,%a0
    move.w  %d4,(%a0,%d3.w)
    rts
.endm

map_tile 0x20000,0x20038,0x24a000
.align 2
map_tile 0x20054,0x20070,0x24d000

.section .demo,"ax"
/* Double each recorded input duration and apply button edges once. */
load_input:
    move.l  (%a0)+,0xffb4b8
    lsl.w   0xffb4ba
    jmp     0x1988

.org 0x20
read_input:
    movem.l %d0,-(%sp)
    move.w  0xffb4b8,%d0
    btst    #0,0xffb4bb
    beq.s   1f
    andi.w  #0xff00,%d0
1:
    move.w  %d0,0xff8dd0
    movem.l (%sp)+,%d0
    rts

.section .retime,"ax"

/* Retain the low fixed-point bit across a pair of steps. */
.macro half_delta value
    asr.l   #1,\value
    bcc.s   1f
    btst    #1,rate_state.w
    beq.s   1f
    addq.l  #1,\value
1:
.endm

/* Actor X/Y are signed 16.16. Keep the original velocities for AI and
 * collision direction tests, and integrate half a tick before collision. */
actor_motion:
    move.l  50(%a0),%d0
    bne.s   actor_half_x
    move.l  10(%a0),%d0
actor_half_x:
    half_delta %d0
    add.l   2(%a0),%d0
    move.l  14(%a0),%d1
    half_delta %d1
    add.l   6(%a0),%d1
    jmp     0x76d4

.org 0x40
/* Count integer ages every other tick while processing the actor every tick. */
actor_age:
    btst    #1,rate_state.w
    bne.s   1f
    addq.w  #1,36(%a0)
1:
    jsr     0x76ae
    jmp     0x47d0

.org 0x60
/* Keep the original step for the gravity accumulator, committing it at
 * the end of each pair. With half displacement each tick, the original
 * discrete position and velocity are recovered at the pair boundary. */
gravity_step:
    btst    #1,rate_state.w
    bne.s   1f
    addi.l  #0x10000,14(%a0)
1:
    tst.l   14(%a0)
    rts

.org 0x80
effect_motion:
    move.l  10(%a0),%d0
    half_delta %d0
    add.l   %d0,2(%a0)
    move.l  14(%a0),%d1
    half_delta %d1
    add.l   %d1,6(%a0)
    move.l  2(%a0),%d0
    move.l  6(%a0),%d1
    jmp     0x723a

.org 0xc0
actor_hit_pause:
    btst    #1,rate_state.w
    bne.s   1f
    subq.w  #1,26(%a0)
    btst    #1,48(%a0)
    jmp     0x4e40
1:
    jmp     0x4f2c

.org 0xe0
actor_cooldown:
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,43(%a0)
1:
    jmp     0x5fc8

.org 0x100
walk_countdown:
    cmpi.b  #-1,27(%a0)
    beq.s   1f
    tst.b   44(%a0)
    bne.s   1f
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,27(%a0)
1:
    jmp     0x61a6

.org 0x120
wait_before_exit:
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,27(%a0)
    beq.s   2f
1:
    jmp     0x61c4
2:
    jmp     0x60d8

.org 0x140
exit_pose_wait:
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,29(%a0)
1:
    jmp     0x61c4

.org 0x180
hit_flash:
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,0xffb25c
1:
    rts

.org 0x1a0
player_damage_tick:
    btst    #1,rate_state.w
    bne.s   1f
    addq.b  #1,0xffb255
    jmp     0x17fae
1:
    rts

.org 0x1c0
player_recovery_input:
    btst    #1,rate_state.w
    bne.s   1f
    addq.b  #1,0xffb256
1:
    rts

.org 0x1e0
effect_age:
    btst    #1,rate_state.w
    bne.s   1f
    addq.w  #1,32(%a0)
1:
    cmpi.b  #6,(%a0)
    jmp     0x71ea

.section .collision,"ax"

/* Run the mailbox collision job on the 68000, using the same boxes and
 * rules as the HuC6280's $2261-$2489 code. The HuC6280 still runs the
 * protection commands. The original sender snapshots the player header
 * and the collidable object list is stable until the original receive. */
.equ cop_mailbox, 0x180000
.equ huc_rom_base, 0xd772-0x2202
.equ huc_player_boxes, huc_rom_base+0x248a
.equ huc_object_boxes, huc_rom_base+0x24da
.equ huc_hit_damage, huc_rom_base+0x2335

local_collision:
    movem.l %d0-%d7/%a0-%a6,-(%sp)
    lea     cop_mailbox,%a6
    moveq   #0,%d7
    move.b  35(%a6),%d7
    beq.w   collision_done

    /* The player table has one bounding box for every pose. Its
     * dimensions and center offsets are little-endian HuC6280 data. */
    moveq   #0,%d0
    move.b  13(%a6),%d0
    add.w   %d0,%d0
    lea     huc_player_boxes,%a1
    move.w  (%a1,%d0.w),%d0
    ror.w   #8,%d0
    lea     huc_rom_base,%a2
    lea     (%a2,%d0.w),%a1
    move.b  15(%a6),%d4
    lsl.w   #8,%d4
    move.b  17(%a6),%d4
    move.w  2(%a1),%d0
    ror.w   #8,%d0
    add.w   %d0,%d4
    move.b  19(%a6),%d5
    lsl.w   #8,%d5
    move.b  21(%a6),%d5
    move.w  4(%a1),%d0
    ror.w   #8,%d0
    add.w   %d0,%d5
    move.w  6(%a1),%d0
    ror.w   #8,%d0
    movea.w %d0,%a5
    move.w  8(%a1),%d6
    ror.w   #8,%d6

    lea     huc_object_boxes,%a3
    lea     0xff983c,%a0
    lea     0xff9cec,%a4
collision_slot:
    moveq   #0,%d0
    move.b  (%a0),%d0
    beq.s   collision_next_slot
    subq.w  #1,%d7
    btst    #0,39(%a0)
    bne.s   collision_next_slot
    tst.b   31(%a0)
    bne.s   collision_next_slot

    add.w   %d0,%d0
    move.w  (%a3,%d0.w),%d0
    ror.w   #8,%d0
    lea     (%a2,%d0.w),%a1
    moveq   #0,%d0
    move.b  22(%a0),%d0
    add.w   %d0,%d0
    move.w  (%a1,%d0.w),%d0
    ror.w   #8,%d0
    lea     (%a2,%d0.w),%a1
    moveq   #0,%d3
    move.b  (%a1),%d3
    addq.l  #2,%a1

collision_box:
    move.w  (%a1),%d1
    ror.w   #8,%d1
    add.w   2(%a0),%d1
    sub.w   %d4,%d1
    bcc.s   1f
    neg.w   %d1
1:
    move.w  4(%a1),%d2
    ror.w   #8,%d2
    add.w   %a5,%d2
    cmp.w   %d2,%d1
    bcc.s   collision_next_box
    move.w  2(%a1),%d1
    ror.w   #8,%d1
    add.w   6(%a0),%d1
    sub.w   %d5,%d1
    bcc.s   2f
    neg.w   %d1
2:
    move.w  6(%a1),%d2
    ror.w   #8,%d2
    add.w   %d6,%d2
    cmp.w   %d2,%d1
    bcs.s   collision_hit
collision_next_box:
    addq.l  #8,%a1
    dbf     %d3,collision_box

collision_next_slot:
    lea     40(%a0),%a0
    tst.w   %d7
    beq.s   collision_done
    cmpa.l  %a4,%a0
    bcs.w   collision_slot

collision_done:
    btst    #0,0xff8fb9
    beq.s   3f
    tst.b   0xffb54f
    bne.s   3f
    move.b  11(%a6),0xffb242
    move.b  23(%a6),0xffb25c
3:
    movem.l (%sp)+,%d0-%d7/%a0-%a6
    rts

collision_hit:
    cmpi.b  #6,(%a0)
    beq.s   4f
    move.b  #4,31(%a0)
    bra.s   5f
4:
    bset    #0,39(%a0)
5:
    move.b  29(%a6),%d0
    or.b    31(%a6),%d0
    bne.s   collision_next_slot
    move.b  #8,23(%a6)
    btst    #1,27(%a6)
    beq.s   collision_next_slot
    lea     huc_hit_damage,%a1
    moveq   #0,%d0
    move.b  (%a0),%d0
    move.b  11(%a6),%d1
    sub.b   (%a1,%d0.w),%d1
    bcc.s   6f
    moveq   #0,%d1
6:
    move.b  %d1,11(%a6)
    bra.s   collision_next_slot

.section .render,"ax"

/* Cache camera-relative X/Y and the actor's flip once before walking
 * its component sprites. Preserve the order, limits, and culling tests. */
render_main_actor:
    tst.w   %d7
    beq.w   render_empty
    cmp.w   (%a3),%d6
    bcs.w   render_empty
    movem.l %a5-%a6,-(%sp)
    move.w  0xff8f7e,%d0
    sub.w   6(%a2),%d0
    addi.w  #255,%d0
    movea.w %d0,%a5
    move.w  0xff8f7c,%d0
    sub.w   2(%a2),%d0
    addi.w  #255,%d0
    movea.w %d0,%a6
    move.b  20(%a2),%d0
    ror.w   #3,%d0
    andi.w  #0x2000,%d0
    movea.w %d0,%a4

render_sprite:
    move.w  (%a1),%d1
    move.w  %d1,%d2
    ext.w   %d1
    add.w   %a5,%d1
    andi.w  #0x01ff,%d1
    cmpi.w  #256,%d1
    bcs.s   1f
    cmpi.w  #384,%d1
    bcs.s   render_next
1:
    andi.w  #0xfe00,%d2
    move.w  %a4,%d3
    eor.w   %d3,%d2
    move.w  %d2,%d5
    or.w    %d2,%d1
    move.w  %d1,(%a0)
    move.w  2(%a1),2(%a0)

    move.w  4(%a1),%d1
    move.w  %d1,%d2
    move.w  %d1,%d4
    ext.w   %d1
    andi.w  #0x0f00,%d2
    tst.b   43(%a2)
    beq.s   2f
    ori.w   #0xf000,%d2
    bra.s   4f
2:
    andi.w  #0xf000,%d4
    cmpi.w  #0xf000,%d4
    bne.s   3f
    move.b  19(%a2),%d4
    ror.w   #4,%d4
    andi.w  #0xf000,%d4
3:
    or.w    %d4,%d2
4:
    btst    #13,%d5
    beq.s   5f
    neg.w   %d1
    subi.w  #16,%d1
5:
    add.w   %a6,%d1
    andi.w  #0x01ff,%d1
    cmpi.w  #256,%d1
    bcs.s   6f
    cmpi.w  #496,%d1
    bcs.s   render_next
6:
    or.w    %d2,%d1
    btst    #0,48(%a2)
    beq.s   7f
    ori.w   #0x0800,%d1
7:
    move.w  %d1,4(%a0)
    ori.w   #0x8000,(%a0)
    addq.w  #1,(%a3)
    addq.l  #8,%a0
render_next:
    addq.l  #6,%a1
    subq.w  #1,%d7
    beq.s   render_done
    cmp.w   (%a3),%d6
    bcc.w   render_sprite
render_done:
    movem.l (%sp)+,%a5-%a6
    lea     0x7c42,%a4
render_empty:
    rts
/* Bit 0 selects a two-VBlank step. Bit 1 marks the first of a
 * pair of one-VBlank steps, when original integer timers hold.
 * The upper bits count updates with spare time before the next IRQ. */
.equ rate_state, -32767
.equ raster_wait, -32764
.equ sprite_pending, -32762
.equ wait_entropy, -32760

.section .cadence,"ax"

adaptive_wait:
    movem.l %d0-%d3,-(%sp)
    moveq   #0,%d0
    move.b  rate_state.w,%d0
    moveq   #0,%d2
measure_slack:
    tst.w   raster_wait.w
    bne.s   have_slack
    addq.w  #1,%d2
    addq.w  #1,wait_entropy.w
    bra.s   measure_slack
have_slack:
    btst    #0,%d0
    beq.s   select_step
wait_second:
    cmpi.w  #2,raster_wait.w
    bcc.s   select_step
    addq.w  #1,wait_entropy.w
    bra.s   wait_second
select_step:
    /* An overrun may leave a ready list after the scheduled VBlank.
     * Let the IRQ publish it before advancing the next gameplay tick. */
    tst.w   sprite_pending.w
    beq.s   select_ready
    moveq   #0,%d2
wait_dma:
    addq.w  #1,wait_entropy.w
    tst.w   sprite_pending.w
    bne.s   wait_dma
select_ready:
    move.w  %d0,%d3
    andi.b  #0xfc,%d3
    /* Keep a margin before the next VBlank. Six consecutive spare
     * budgets are required before returning to one-VBlank steps. */
    cmpi.w  #650,%d2
    bcc.s   slack_ok
    moveq   #0,%d3
    bra.s   preserve_pair
slack_ok:
    cmpi.b  #24,%d3
    bcc.s   preserve_pair
    addq.b  #4,%d3
preserve_pair:
    btst    #1,%d0
    bne.s   store_step
    tst.b   %d3
    beq.s   slow_step
    btst    #0,%d0
    beq.s   fast_pair
    cmpi.b  #24,%d3
    bcc.s   fast_pair
slow_step:
    bset    #0,%d3
    bra.s   store_step
fast_pair:
    bset    #1,%d3
store_step:
    move.b  %d3,rate_state.w
    movem.l (%sp)+,%d0-%d3
    jmp     0x17f8

.org 0x90
adaptive_init:
    bset    #0,0xff8fb9
    move.b  #1,rate_state.w
    jmp     0x3a46

.org 0xb0
demo_countdown:
    subq.w  #1,0xffb538
    beq.s   demo_end
    btst    #0,rate_state.w
    beq.s   demo_resume
    subq.w  #1,0xffb538
    bne.s   demo_resume
demo_end:
    jmp     0x36c6
demo_resume:
    jmp     0x36de

.org 0xe0
demo_input_age:
    subq.w  #1,0xffb4ba
    beq.s   demo_input_next
    btst    #0,rate_state.w
    beq.s   demo_input_sample
    subq.w  #1,0xffb4ba
    bne.s   demo_input_sample
demo_input_next:
    jmp     0x1974
demo_input_sample:
    jmp     0x198e

.section .steps,"ax"

.macro scale_pair x,y
    btst    #0,rate_state.w
    beq.s   1f
    asl.l   #8,\x
    asl.l   #8,\y
    bra.s   2f
1:
    asl.l   #7,\x
    asl.l   #7,\y
2:
.endm

adaptive_walk:
    ext.l   %d3
    muls.w  %d1,%d3
    muls.w  %d1,%d2
    scale_pair %d2,%d3
    jmp     0x182d0

.org 0x20
adaptive_jump_vector:
    scale_pair %d0,%d1
    tst.b   0xffb3c8
    jmp     0x18de4

.org 0x40
adaptive_jump_push:
    btst    #0,rate_state.w
    beq.s   1f
    asl.l   #8,%d2
    bra.s   2f
1:
    asl.l   #7,%d2
2:
    add.l   %d2,%d0
    tst.b   0xffb3c9
    jmp     0x18e0a

.org 0x60
adaptive_jump_acceleration:
    btst    #0,rate_state.w
    beq.s   1f
    addi.w  #100,%d2
    bra.s   2f
1:
    addi.w  #50,%d2
2:
    move.w  %d2,0xffb254
    jmp     0x18e3c

.org 0x80
adaptive_jump_integrate:
    btst    #0,rate_state.w
    beq.s   1f
    asl.l   #8,%d2
    add.l   %d2,%d1
    move.l  %d0,0xffb238
    jmp     0x18e60
1:
    jmp     jump_gravity

.org 0xa0
adaptive_fall_cap:
    btst    #0,rate_state.w
    beq.s   1f
    cmpi.w  #5,%d1
    bcs.s   2f
    addq.w  #4,%d0
    jmp     0x18e7e
1:
    cmpi.w  #3,%d1
    bcs.s   2f
    addq.w  #2,%d0
    jmp     0x18e7e
2:
    jmp     0x18e86

.org 0xe0
adaptive_actor:
    btst    #0,rate_state.w
    beq.s   1f
    move.l  2(%a0),%d0
    tst.l   50(%a0)
    jmp     0x76c0
1:
    jmp     actor_motion

.org 0x100
adaptive_effect:
    btst    #0,rate_state.w
    beq.s   1f
    move.l  2(%a0),%d0
    add.l   10(%a0),%d0
    jmp     0x722a
1:
    jmp     effect_motion

.org 0x120
adaptive_landing:
    btst    #0,rate_state.w
    bne.s   1f
    move.l  0xff9cec,2(%a0)
    move.l  0xff9cf0,6(%a0)
    rts
1:
    move.w  0xff9cec,2(%a0)
    move.w  0xff9cf0,6(%a0)
    rts

.org 0x150
adaptive_shot:
    move.w  (%a1,%d2.w),%d2
    btst    #0,rate_state.w
    bne.s   1f
    lsr.w   #1,%d2
1:
    muls.w  %d2,%d0
    jmp     0x11316

.org 0x180
adaptive_camera:
    move.w  #3,%d1
    btst    #0,rate_state.w
    beq.s   1f
    add.w   %d1,%d1
1:
    move.w  (%a0),%d0
    beq.s   camera_zero
    bmi.s   camera_negative
    cmp.w   %d1,%d0
    bls.s   camera_unclamped
    sub.w   %d1,%d0
    bra.s   camera_clamped
camera_negative:
    neg.w   %d1
    cmp.w   %d1,%d0
    bcc.s   camera_unclamped
    sub.w   %d1,%d0
camera_clamped:
    move.l  %d3,-(%sp)
    move.w  %d1,%d3
    move.w  %d0,%d1
    move.w  %d3,%d0
    move.l  (%sp)+,%d3
    move.w  (%a2),%d2
    bra.s   camera_write
camera_unclamped:
    clr.w   %d1
camera_write:
    move.w  %d0,(%a1)
    move.w  %d1,(%a0)
    bra.s   camera_idle
camera_zero:
    clr.w   %d1
camera_idle:
    move.w  %d2,(%a2)
    rts

.org 0x1e0
effect_acceleration:
    btst    #0,rate_state.w
    bne.s   1f
    addi.l  #0x2000,14(%a0)
    bra.s   2f
1:
    addi.l  #0x4000,14(%a0)
2:
    jmp     0x7580

.section .timers,"ax"

.macro tick_gate continue
    btst    #1,rate_state.w
    beq.s   1f
    jmp     \continue
1:
.endm

shoot_cooldown:
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,0xffb24a
1:
    rts

.org 0x20
shoot_pose_clock:
    tick_gate 0x18f96
    addq.b  #1,0xffb25d
    jmp     0x18f66

.org 0x40
walk_pose_clock:
    tick_gate 0x19040
    addq.b  #1,0xffb24d
    jmp     0x19028

.org 0x60
walk_pose_other:
    tick_gate 0x190c6
    addq.b  #1,0xffb24d
    jmp     0x190b6

.org 0x80
player_pose_other:
    tick_gate 0x191be
    addq.b  #1,0xffb24b
    jmp     0x1919c

.org 0xa0
actor_pose_clock:
    tick_gate 0x66f6
    tst.b   29(%a0)
    beq.s   1f
    jmp     0x66f2
1:
    jmp     0x66da

.org 0xc0
actor_pose_other:
    tick_gate 0x6b3e
    tst.b   29(%a0)
    beq.s   1f
    jmp     0x6b3a
1:
    jmp     0x6b22

.org 0xe0
actor_pose_alt:
    tick_gate 0x8be6
    tst.b   29(%a0)
    bne.s   1f
    jmp     0x8bce
1:
    jmp     0x8bc8

.org 0x100
actor_exit_clock:
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,27(%a0)
1:
    rts

.org 0x120
actor_pose_special:
    tick_gate 0x903a
    tst.w   28(%a0)
    bne.s   1f
    jmp     0x9022
1:
    jmp     0x901c

.org 0x140
player_death_clock:
    tick_gate 0x17df2
    subq.b  #1,0xffb254
    jmp     0x17de2

.org 0x160
shake_clock:
    btst    #1,rate_state.w
    bne.s   1f
    subq.b  #1,0xffb546
1:
    rts

.org 0x180
effect_frames:
    tick_gate 0x72d4
    move.b  36(%a0),%d3
    andi.w  #255,%d3
    jmp     0x7292

.org 0x1a0
effect_cleanup:
    tick_gate 0x731a
    subq.b  #1,31(%a0)
    beq.s   1f
    jmp     0x731a
1:
    jmp     0x7202

.org 0x1c0
projectile_pose_clock:
    btst    #1,rate_state.w
    beq.s   1f
    rts
1:
    move.b  12(%a0),%d0
    andi.b  #1,%d0
    jmp     0x113b8

.section .spritecopy,"ax"

/* Pack four eight-byte components at a time into the sprite DMA list.
 * Leave the original buffer clearing and 252-component limit in place. */
copy_sprite_group:
    movem.l %d2-%d4/%d6/%a3-%a6,-(%sp)
    move.w  #252,%d6
    sub.w   %d7,%d6
    cmp.w   %d6,%d0
    bcc.s   1f
    move.w  %d0,%d6
1:
    sub.w   %d6,%d0
    add.w   %d6,%d7
    subq.w  #4,%d6
    bcs.s   3f
2:
    movem.l (%a2)+,%d1-%d4/%a3-%a6
    movem.l %d1-%d4/%a3-%a6,(%a0)
    lea     32(%a0),%a0
    subq.w  #4,%d6
    bcc.s   2b
3:
    addq.w  #3,%d6
    bmi.s   5f
4:
    move.l  (%a2)+,(%a0)+
    move.l  (%a2)+,(%a0)+
    dbf     %d6,4b
5:
    movem.l (%sp)+,%d2-%d4/%d6/%a3-%a6
    tst.w   %d0
    bne.s   6f
    jmp     0x1848
6:
    jmp     0x1850

.section .forced_motion,"ax"

/* Both the ordinary walk and the scripted recovery path enter here. */
forced_walk_step:
    moveq   #0,%d4
    move.l  %d4,%d5
    move.b  0xffb3c8,%d4
    beq.s   2f
    ext.w   %d4
    swap    %d4
    btst    #0,rate_state.w
    bne.s   1f
    asr.l   #1,%d4
1:
    move.l  %d4,%d2
2:
    move.b  0xffb3c9,%d5
    beq.s   4f
    ext.w   %d5
    swap    %d5
    btst    #0,rate_state.w
    bne.s   3f
    asr.l   #1,%d5
3:
    move.l  %d5,%d2
4:
    jmp     0x182f0

.org 0x50
forced_jump_x:
    moveq   #0,%d0
    move.b  0xffb3c8,%d0
    ext.w   %d0
    swap    %d0
    btst    #0,rate_state.w
    bne.s   1f
    asr.l   #1,%d0
1:
    jmp     0x18df2
