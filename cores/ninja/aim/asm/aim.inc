/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

.text
    /* Keep both rotary position histories current. When the stick is
     * centered the original routine alone controls the orientation. */
    jsr     rotary_update
    btst    #7,0xffff8016.w
    beq.s   done
    movem.l %d0-%d2/%a0,-(%sp)
    btst    #7,0xffff8017.w
    beq.s   player2
    move.w  0x30c00c,%d0
    lea     0xffff8066.w,%a0
    bsr.s   aim
player2:
    btst    #6,0xffff8017.w
    beq.s   restore
    move.w  0x30c00e,%d0
    lea     0xffff80aa.w,%a0
    bsr.s   aim
restore:
    movem.l (%sp)+,%d0-%d2/%a0
done:
    rts

/* The port returns signed Y:X. Map both dead-zoned axes to the
 * game's orientation units, clockwise from up in steps of four. */
aim:
    move.w  %d0,%d1
    lsr.w   #8,%d1
    moveq   #0,%d2
    cmpi.b  #-64,%d0
    ble.s   left
    cmpi.b  #64,%d0
    blt.s   vertical
    moveq   #8,%d2
    cmpi.b  #-64,%d1
    ble.s   diagonal_up
    cmpi.b  #64,%d1
    blt.s   save
    moveq   #12,%d2
    bra.s   save
left:
    moveq   #24,%d2
    cmpi.b  #-64,%d1
    ble.s   diagonal_left_up
    cmpi.b  #64,%d1
    blt.s   save
    moveq   #20,%d2
    bra.s   save
diagonal_up:
    moveq   #4,%d2
    bra.s   save
diagonal_left_up:
    moveq   #28,%d2
    bra.s   save
vertical:
    cmpi.b  #-64,%d1
    ble.s   save
    cmpi.b  #64,%d1
    blt.s   neutral
    moveq   #16,%d2
save:
    move.b  %d2,(%a0)
neutral:
    rts
