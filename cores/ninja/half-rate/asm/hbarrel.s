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
