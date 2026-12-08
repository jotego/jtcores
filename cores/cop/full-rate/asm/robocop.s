/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

.text
 * -O binary to compare the code with the words installed by the probe.
 */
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

/* MOVEP.L transfers four data bytes through the DEM-01 low byte lane.
 * Keep the original byte order and mailbox protocol. */
.org 0x140
send_actors:
    move.l  %d1,-(%sp)
    move.w  #59,%d7
1:
    .irp offset,1,9,17,25,33
    move.l  (%a1)+,%d1
    movep.l %d1,\offset(%a0)
    .endr
    lea     40(%a0),%a0
    dbf     %d7,1b
    move.b  %d1,%d0
    move.l  (%sp)+,%d1
    tst.w   %d0
    jmp     0x7628

.org 0x180
receive_actors:
    move.l  %d1,-(%sp)
    move.w  #59,%d7
1:
    .irp offset,1,9,17,25,33
    movep.l \offset(%a0),%d1
    move.l  %d1,(%a1)+
    .endr
    lea     40(%a0),%a0
    dbf     %d7,1b
    move.b  %d1,%d0
    ori.w   #0xff00,%d0
    move.l  (%sp)+,%d1
    tst.b   %d0
    jmp     0x7688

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
