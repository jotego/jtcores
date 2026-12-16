    .equ camera_origin, 0x1000
    .equ foreground_y, 0xffffed28
    .equ sprite_staging, 0xfffff400
    .equ camp_spawn_init, 0xc1c8
    .equ allocate_palette, 0x3f6e
    .equ camp_active, 0xffffecc0
    .equ stage_ticks, 0xffffec2a
    .equ palette_slots, 0xfffff100
    .equ last_sprite_offset, 0x7f0
    .equ frame_table, 0x61320
    .equ frog_palette, 0x6d
    .equ frog_first_frame, 588
    .equ frog_delay, 120
    .equ hop_ticks, 24
    .equ hop_stride, 40
    .equ hop_count, 9
    .equ frog_start_x, 522
    .equ frog_ground_y, 157
    .equ camp_ground_height, 0xffffc454
    .equ sprite_y_bias, 0xffffecfa
    .equ world_sprite_order, 0xffffe604
    .equ world_sprite_id, 4
    .equ world_order_size, 6
    .equ sprite_entry_size, 16

    .section .camp,"ax"
camp_init:
    jsr camp_spawn_init
    movem.l %d0-%d2/%a0-%a1/%a6,-(%sp)
    lea -12(%sp),%sp
    movea.l %sp,%a6
    move.b #frog_palette,11(%a6)
    jsr allocate_palette
    lea 12(%sp),%sp
    movem.l (%sp)+,%d0-%d2/%a0-%a1/%a6
    rts

    .org 0x30,0xff
mark_world_sprites:
    movea.l %a2,%a4
    lea (world_sprite_order+world_sprite_id).w,%a0
    lea sprite_staging.w,%a1
    rts

    .org 0x40,0xff
finish_sprite_list:
    tst.b camp_active.w
    beq.s draw_glints
    movea.l %a2,%a5
    bsr.s draw_frog
    cmpa.l %a5,%a2
    beq.s draw_glints
    bsr.w sort_frog

draw_glints:
    bsr.w draw_potion_sparkles

terminate_list:
    move.w #-1,(%a2)
    move.w #-1,4(%a2)
    rts

draw_frog:
    move.w %a2,%d0
    cmpi.w #last_sprite_offset,%d0
    bhs.w frog_done
    moveq #0,%d0
    move.w stage_ticks.w,%d0
    subi.w #frog_delay,%d0
    cmpi.w #hop_ticks*hop_count,%d0
    bhs.w frog_done
    moveq #0,%d5
    move.b (palette_slots+frog_palette).w,%d5
    cmpi.b #63,%d5
    bhs.w frog_done

    divu.w #hop_ticks,%d0
    move.w %d0,%d1
    mulu.w #hop_stride,%d1
    swap %d0
    lsl.w #1,%d0
    lea hop_motion(%pc),%a0
    move.w (%a0,%d0.w),%d3
    moveq #0,%d2
    move.b %d3,%d2
    add.w %d2,%d1
    neg.w %d1
    addi.w #frog_start_x,%d1
    lsr.w #8,%d3
    move.w %d3,%d2
    lsr.w #2,%d3
    andi.w #3,%d2
    mulu.w #6,%d2
    lea (frame_table+6*frog_first_frame).l,%a0
    move.w (%a0,%d2.w),%d4
    move.l 2(%a0,%d2.w),%d2
    lea frame_table.l,%a0
    moveq #0,%d0
    move.b (%a0,%d4.w),%d0
    moveq #0,%d6
    move.b 1(%a0,%d4.w),%d6
    sub.w %d6,%d1
    cmpi.w #509,%d1
    bhs.s frog_done

    neg.w %d3
    addi.w #frog_ground_y,%d3
    sub.w %d0,%d3
    move.w %d3,%d4
    add.w %d0,%d4
    lsl.w #8,%d4
    or.w %d3,%d4
    move.w %d4,(%a2)+
    move.w %d1,(%a2)+
    lsr.w #1,%d6
    move.w %d6,%d4
    ori.w #0x0100,%d4
    move.w %d4,(%a2)+
    lsr.l #1,%d2
    subq.w #1,%d6
    add.l %d6,%d2
    move.w %d2,(%a2)+
    swap %d2
    lsl.w #8,%d2
    ori.w #0xf0c0,%d2
    or.w %d5,%d2
    move.w %d2,(%a2)+
    clr.w (%a2)+
    addq.l #4,%a2

frog_done:
    rts

    .macro hop_step height, frame, distance
    .byte 4*\height+\frame, \distance
    .endm

hop_motion:
    hop_step  0, 0,  0
    hop_step  1, 1,  2
    hop_step  4, 1,  5
    hop_step  6, 1,  7
    hop_step  8, 2, 10
    hop_step 10, 2, 12
    hop_step 11, 2, 15
    hop_step 12, 2, 17
    hop_step 12, 2, 20
    hop_step 12, 2, 22
    hop_step 11, 2, 25
    hop_step 10, 3, 27
    hop_step  8, 3, 30
    hop_step  6, 3, 32
    hop_step  4, 3, 35
    hop_step  1, 3, 37
    .rept hop_ticks-16
    hop_step  0, 0, 40
    .endr

sort_frog:
    move.w #frog_ground_y+camera_origin,%d0
    add.w foreground_y.w,%d0
    sub.w sprite_y_bias.w,%d0
    sub.w camp_ground_height.w,%d0
    mulu.w #4,%d0
    divu.w #3,%d0
    addi.w #camera_origin,%d0
    add.w %d0,%d0
    lea world_sprite_order.w,%a0

find_frog_slot:
    tst.b world_sprite_id(%a0)
    bmi.s move_frog
    cmp.w (%a0),%d0
    bls.s move_frog
    lea world_order_size(%a0),%a0
    lea sprite_entry_size(%a4),%a4
    bra.s find_frog_slot

move_frog:
    cmpa.l %a4,%a5
    bls.s frog_sorted
    movem.l (%a5),%d1-%d3

shift_sprite:
    movem.l -sprite_entry_size(%a5),%d4-%d6
    movem.l %d4-%d6,(%a5)
    lea -sprite_entry_size(%a5),%a5
    cmpa.l %a4,%a5
    bhi.s shift_sprite
    movem.l %d1-%d3,(%a4)

frog_sorted:
    rts

    .equ camp_items, 0xffffdc00
    .equ camp_item_count, 8
    .equ actor_size, 0x80
    .equ actor_flags, 0
    .equ actor_update, 2
    .equ actor_frame, 6
    .equ actor_sprite, 8
    .equ actor_bounces_left, 0x25
    .equ actor_vertical_speed, 0x4c
    .equ actor_ground_flags, 0x58
    .equ landed, 4
    .equ dropped_item_update, 0x17e9c
    .equ potion_frame, 517
    .equ initial_bounce_count, 5
    .equ short_glint, 0x7e798+12
    .equ full_glint, 0x6388a
    .equ glint_bank_word, 0xf000+((full_glint>>17)<<8)
    .equ glint_cel_size, 10
    .equ first_speed, -1536
    .equ bright_speed, -1088
    .equ fade_speed, -256
    .equ end_speed, 256

    .section .sparkles,"ax"
draw_potion_sparkles:
    lea camp_items.w,%a0
    moveq #camp_item_count-1,%d7

next_item:
    move.w %a2,%d0
    cmpi.w #last_sprite_offset,%d0
    bhs.w sparkles_done
    move.b actor_flags(%a0),%d0
    andi.b #0x88,%d0
    cmpi.b #0x88,%d0
    bne.s skip_item
    cmpi.l #dropped_item_update,actor_update(%a0)
    bne.s skip_item
    cmpi.w #potion_frame,actor_frame(%a0)
    bne.s skip_item
    cmpi.b #initial_bounce_count,actor_bounces_left(%a0)
    bne.s skip_item
    btst #landed,actor_ground_flags(%a0)
    bne.s skip_item
    move.w actor_vertical_speed(%a0),%d0
    cmpi.w #first_speed,%d0
    blt.s skip_item
    cmpi.w #end_speed,%d0
    bge.s skip_item
    bsr.s draw_glint

skip_item:
    lea actor_size(%a0),%a0
    dbf %d7,next_item

sparkles_done:
    rts

draw_glint:
    lea glint_cels(%pc),%a3
    cmpi.w #bright_speed,%d0
    blt.s glint_cel
    lea glint_cel_size(%a3),%a3
    cmpi.w #fade_speed,%d0
    blt.s glint_cel
    lea glint_cel_size(%a3),%a3

glint_cel:
    moveq #0,%d0
    move.b actor_sprite(%a0),%d0
    lsl.w #4,%d0
    addi.w #sprite_staging&0xffff,%d0
    movea.w %d0,%a1
    moveq #0,%d1
    move.b 1(%a1),%d1
    sub.w (%a3)+,%d1
    cmpi.w #220,%d1
    bhs.s glint_done
    move.w %d1,%d0
    add.w (%a3)+,%d0
    lsl.w #8,%d0
    or.w %d1,%d0
    move.w 2(%a1),%d1
    add.w (%a3)+,%d1
    cmpi.w #512,%d1
    bhs.s glint_done
    move.w %d0,(%a2)+
    move.w %d1,(%a2)+
    move.w (%a3)+,(%a2)+
    move.w (%a3),(%a2)+
    move.w 8(%a1),%d0
    andi.w #0x00ff,%d0
    ori.w #glint_bank_word,%d0
    move.w %d0,(%a2)+
    clr.w (%a2)+
    addq.l #4,%a2
glint_done:
    rts

glint_cels:
    .word 2,3,8,6,(short_glint/2)&0xffff
    .word 5,4,8,7,(full_glint/2)&0xffff
    .word 7,3,10,6,(short_glint/2)&0xffff

    .equ area, 0xffffed4a
    .equ tile_palette_set, 0xffffec95
    .equ palette_event, 0xffffee00
    .equ palette_ram, 0x140000
    .equ woods_sunset_event, 1
    .equ last_keyframe, 7
    .equ sunset_keyframe_start, 15
    .equ sunset_quarter, 4
    .equ sunset_step_colors, 3*16
    .equ sunset_group_colors, last_keyframe*sunset_step_colors

    .text
sunset_step:
    cmpi.w #sunset_keyframe_start-sunset_quarter,(%a0)
    beq.s check_sunset
    cmpi.w #sunset_keyframe_start-2*sunset_quarter,(%a0)
    beq.s check_sunset
    cmpi.w #sunset_keyframe_start-3*sunset_quarter,(%a0)
    bne.w advance_palette_group

check_sunset:
    tst.b area.w
    bne.w advance_palette_group
    tst.b camp_active.w
    bne.w advance_palette_group
    cmpi.b #woods_sunset_event,palette_event.w
    bne.w advance_palette_group
    cmpi.b #last_keyframe,2(%a0)
    bhs.w advance_palette_group

    movem.l %d0-%d1/%a1-%a2,-(%sp)
    mulu.w #sunset_group_colors,%d0
    lea sunset_colors.l,%a1
    adda.w %d0,%a1
    moveq #0,%d0
    move.b 2(%a0),%d0
    mulu.w #sunset_step_colors,%d0
    adda.w %d0,%a1
    moveq #sunset_keyframe_start-sunset_quarter,%d1
    sub.w (%a0),%d1
    lsl.w #2,%d1
    adda.w %d1,%a1
    lea palette_ram.l,%a2
    adda.w 8(%a0),%a2
    move.w 10(%a0),%d0
copy_sunset_colors:
    move.l (%a1),(%a2)+
    move.l 4(%a1),(%a2)+
    move.l 8(%a1),(%a2)+
    move.l 12(%a1),(%a2)+
    dbra %d0,copy_sunset_colors
    movem.l (%sp)+,%d0-%d1/%a1-%a2

advance_palette_group:
    subq.w #1,(%a0)
    adda.w #12,%a0
    rts

    .equ update_palette_events, 0x3586
    .equ palette_event_active, 0xffffee01
    .equ scroll_progress, 0xffffed32
    .equ vblank_count, 0xffffff80
    .equ turtle_village, 1
    .equ village_tile_palette_set, 2
    .equ village_start_event, 3
    .equ village_waves_start, 0x1350
    .equ wave_sprite_palette, 0x21
    .equ sprite_palette_owners, 0xfffff080
    .equ first_wave_color, 8
    .equ wave_color_count, 4
    .equ wave_rom_colors, 0x37e04+28*wave_sprite_palette+2*(first_wave_color-1)
    .equ wave_ram_colors, palette_ram+0x800+2*first_wave_color
    .equ village_end_progress, 0x14c0
    .equ shore_palette, 0x5e0
    .equ sea_palette, 0x630
    .equ palette_keyframes_size, 8*18

    .section .water,"ax"
palette_vblank:
    jsr update_palette_events
    cmpi.b #turtle_village,area.w
    bne.w finish_palette_vblank
    cmpi.b #village_tile_palette_set,tile_palette_set.w
    bne.w finish_palette_vblank
    tst.b camp_active.w
    bne.w finish_palette_vblank
    movem.l %d0-%d4/%a0-%a3,-(%sp)
    bsr.w update_wave_palette

    moveq #0,%d0
    move.b palette_event.w,%d0
    subq.w #village_start_event,%d0
    cmpi.w #2,%d0
    bhi.w finish_water
    mulu.w #24,%d0
    lea water_palettes(%pc),%a2
    adda.w %d0,%a2
    movea.l (%a2)+,%a0
    movea.l (%a2)+,%a1
    tst.b palette_event_active.w
    beq.s water_sources_ready
    move.l (%a2)+,%d1
    beq.w finish_water
    movea.l %d1,%a3
    movea.l (%a3),%a0
    movea.l (%a2)+,%a3
    movea.l (%a3),%a1
    move.l (%a2)+,%d1
    cmpa.l %d1,%a0
    blo.w finish_water
    addi.l #palette_keyframes_size,%d1
    cmpa.l %d1,%a0
    bhs.w finish_water
    move.l (%a2),%d1
    cmpa.l %d1,%a1
    blo.w finish_water
    addi.l #palette_keyframes_size,%d1
    cmpa.l %d1,%a1
    bhs.w finish_water

water_sources_ready:
    move.w stage_ticks.w,%d0
    lsr.w #2,%d0
    lea water_glint(%pc),%a2
    moveq #0,%d4
    cmpi.w #village_end_progress,scroll_progress.w
    bhs.s write_water_colors
    moveq #15,%d4
write_water_colors:
    move.w %d0,%d1
    and.w %d4,%d1
    add.w %d1,%d1
    move.w 6(%a0),%d2
    add.w (%a2,%d1.w),%d2
    move.w %d2,(palette_ram+shore_palette+6).l

    addq.w #4,%d0
    move.w %d0,%d1
    and.w %d4,%d1
    add.w %d1,%d1
    move.w 8(%a0),%d2
    add.w (%a2,%d1.w),%d2
    move.w %d2,(palette_ram+shore_palette+8).l

    addq.w #2,%d0
    move.w %d0,%d1
    and.w %d4,%d1
    add.w %d1,%d1
    move.w 6(%a1),%d2
    add.w (%a2,%d1.w),%d2
    move.w %d2,(palette_ram+sea_palette+6).l

    addq.w #4,%d0
    and.w %d4,%d0
    add.w %d0,%d0
    move.w 8(%a1),%d2
    add.w (%a2,%d0.w),%d2
    move.w %d2,(palette_ram+sea_palette+8).l
finish_water:
    movem.l (%sp)+,%d0-%d4/%a0-%a3
finish_palette_vblank:
    addq.l #1,vblank_count.w
    rts

update_wave_palette:
    moveq #0,%d0
    move.b (palette_slots+wave_sprite_palette).w,%d0
    cmpi.b #63,%d0
    bhs.s finish_wave_palette
    add.w %d0,%d0
    lea sprite_palette_owners.w,%a3
    cmpi.w #wave_sprite_palette,(%a3,%d0.w)
    bne.s finish_wave_palette
    lsl.w #4,%d0
    lea wave_ram_colors.l,%a0
    adda.w %d0,%a0
    lea wave_rom_colors.l,%a1
    lea water_glint(%pc),%a2

    moveq #0,%d4
    cmpi.w #village_waves_start,scroll_progress.w
    blo.s wave_phase
    cmpi.w #village_end_progress,scroll_progress.w
    bhs.s wave_phase
    moveq #15,%d4

wave_phase:
    move.w stage_ticks.w,%d0
    lsr.w #2,%d0
    moveq #wave_color_count-1,%d3

write_wave_color:
    move.w %d0,%d1
    and.w %d4,%d1
    add.w %d1,%d1
    move.w (%a1)+,%d2
    add.w (%a2,%d1.w),%d2
    move.w %d2,(%a0)+
    addq.w #5,%d0
    dbra %d3,write_wave_color

finish_wave_palette:
    rts

water_palettes:
    .long 0x67870,0x678c0,0xffffee98,0xffffeea4,0x69162,0x691f6
    .long 0x691e0,0x69274,0xffffee38,0xffffee50,0x694dc,0x69604
    .long 0x6955a,0x69682,0,0,0,0

water_glint:
    .word 0,0,0x0100,0x0210,0x0210,0x0320,0x0421,0x0421
    .word 0x0421,0x0421,0x0320,0x0210,0x0210,0x0100,0,0

    .section .sunset_data,"a"
sunset_colors:
sunset_palette_570:
    .word 0xffff, 0x1356, 0x1467, 0x1578, 0x3344, 0x2445, 0x0678, 0x0889
    .word 0xffff, 0x1356, 0x1467, 0x1578, 0x3344, 0x2445, 0x0678, 0x0889
    .word 0xffff, 0x1356, 0x1467, 0x1578, 0x3344, 0x2445, 0x0678, 0x0889
    .word 0xffff, 0x2347, 0x2458, 0x2569, 0x1344, 0x3445, 0x2668, 0x2879
    .word 0xffff, 0x2347, 0x2458, 0x2569, 0x1344, 0x3445, 0x2668, 0x2879
    .word 0xffff, 0x2347, 0x2458, 0x2569, 0x1344, 0x3445, 0x2668, 0x2879
    .word 0xffff, 0x0347, 0x0458, 0x0569, 0x1344, 0x3445, 0x6568, 0x6779
    .word 0xffff, 0x0347, 0x0458, 0x0569, 0x1344, 0x3445, 0x6568, 0x6779
    .word 0xffff, 0x0347, 0x0458, 0x0569, 0x1344, 0x3445, 0x6568, 0x6779
    .word 0xffff, 0x4247, 0x4358, 0x4469, 0x1344, 0x2446, 0x2568, 0x2779
    .word 0xffff, 0x4247, 0x4358, 0x4469, 0x1344, 0x2446, 0x2568, 0x2779
    .word 0xffff, 0x4247, 0x4358, 0x4469, 0x1344, 0x2446, 0x2568, 0x2779
    .word 0xffff, 0x4247, 0x4358, 0x4469, 0x5244, 0x6346, 0x6468, 0x6679
    .word 0xffff, 0x4247, 0x4358, 0x4469, 0x5244, 0x6346, 0x6468, 0x6679
    .word 0xffff, 0x4247, 0x4358, 0x4469, 0x5244, 0x6346, 0x6468, 0x6679
    .word 0xffff, 0x0247, 0x0358, 0x0469, 0x5244, 0x2346, 0x2468, 0x2679
    .word 0xffff, 0x0247, 0x0358, 0x0469, 0x5244, 0x2346, 0x2468, 0x2679
    .word 0xffff, 0x0247, 0x0358, 0x0469, 0x5244, 0x2346, 0x2468, 0x2679
    .word 0xffff, 0x0247, 0x0358, 0x0469, 0x5244, 0x6246, 0x2468, 0x6579
    .word 0xffff, 0x0247, 0x0358, 0x0469, 0x5244, 0x6246, 0x2468, 0x6579
    .word 0xffff, 0x0247, 0x0358, 0x0469, 0x5244, 0x2246, 0x2468, 0x2579
sunset_palette_4f0:
    .word 0xffff, 0x3344, 0x3555, 0x3666, 0x2777, 0x3888, 0x3999, 0x3aaa
    .word 0xffff, 0x3344, 0x3555, 0x3666, 0x2777, 0x3888, 0x3999, 0x3aaa
    .word 0xffff, 0x3344, 0x3555, 0x3666, 0x2777, 0x3888, 0x3999, 0x3aaa
    .word 0xffff, 0x3344, 0x0556, 0x6567, 0x3777, 0x2889, 0x689a, 0x2aab
    .word 0xffff, 0x3344, 0x0556, 0x6567, 0x3777, 0x2889, 0x689a, 0x2aab
    .word 0xffff, 0x3344, 0x0556, 0x2567, 0x3777, 0x2889, 0x289a, 0x2aab
    .word 0xffff, 0x1344, 0x2546, 0x3567, 0x2778, 0x3889, 0x389a, 0x3aab
    .word 0xffff, 0x1344, 0x2546, 0x3567, 0x2778, 0x3889, 0x389a, 0x3aab
    .word 0xffff, 0x1344, 0x2546, 0x3567, 0x2778, 0x3889, 0x389a, 0x3aab
    .word 0xffff, 0x1344, 0x6446, 0x6468, 0x3778, 0x678a, 0x679b, 0x69ac
    .word 0xffff, 0x1344, 0x6446, 0x6468, 0x3778, 0x678a, 0x679b, 0x69ac
    .word 0xffff, 0x1344, 0x2446, 0x6468, 0x3778, 0x678a, 0x679b, 0x69ac
    .word 0xffff, 0x5244, 0x6346, 0x6468, 0x6679, 0x678a, 0x679b, 0x29ac
    .word 0xffff, 0x5244, 0x6346, 0x6468, 0x6679, 0x678a, 0x679b, 0x29ac
    .word 0xffff, 0x5244, 0x6346, 0x6468, 0x6679, 0x678a, 0x679b, 0x29ac
    .word 0xffff, 0x5244, 0x2346, 0x2468, 0x2679, 0x278a, 0x279b, 0x68ac
    .word 0xffff, 0x5244, 0x2346, 0x2468, 0x2679, 0x668a, 0x279b, 0x68ac
    .word 0xffff, 0x5244, 0x2346, 0x2468, 0x2679, 0x268a, 0x279b, 0x68ac
    .word 0xffff, 0x5244, 0x6246, 0x2468, 0x6579, 0x268a, 0x279b, 0x28ac
    .word 0xffff, 0x5244, 0x6246, 0x2468, 0x6579, 0x268a, 0x279b, 0x28ac
    .word 0xffff, 0x5244, 0x2246, 0x2468, 0x2579, 0x268a, 0x279b, 0x28ac
sunset_palette_490:
    .word 0xffff, 0x1467, 0x1578, 0x1689, 0x179a, 0x7356, 0x5466, 0x2667
    .word 0xffff, 0x1467, 0x1578, 0x1689, 0x179a, 0x7356, 0x5466, 0x2667
    .word 0xffff, 0x1467, 0x1578, 0x1689, 0x179a, 0x3356, 0x5466, 0x2667
    .word 0xffff, 0x2458, 0x2569, 0x267a, 0x278b, 0x0357, 0x4467, 0x7567
    .word 0xffff, 0x2458, 0x2569, 0x267a, 0x278b, 0x0357, 0x4467, 0x7567
    .word 0xffff, 0x2458, 0x2569, 0x267a, 0x278b, 0x0357, 0x4467, 0x7567
    .word 0xffff, 0x0458, 0x0569, 0x067a, 0x078b, 0x2347, 0x7457, 0x0568
    .word 0xffff, 0x0458, 0x0569, 0x067a, 0x078b, 0x2347, 0x7457, 0x0568
    .word 0xffff, 0x0458, 0x0569, 0x067a, 0x078b, 0x2347, 0x7457, 0x0568
    .word 0xffff, 0x4358, 0x0569, 0x457a, 0x468b, 0x0347, 0x5457, 0x6458
    .word 0xffff, 0x4358, 0x0569, 0x457a, 0x468b, 0x0347, 0x5457, 0x6458
    .word 0xffff, 0x4358, 0x0569, 0x457a, 0x468b, 0x0347, 0x5457, 0x6458
    .word 0xffff, 0x4358, 0x4569, 0x457a, 0x468b, 0x4247, 0x7447, 0x0458
    .word 0xffff, 0x4358, 0x4569, 0x457a, 0x468b, 0x4247, 0x7447, 0x0458
    .word 0xffff, 0x4358, 0x4569, 0x457a, 0x468b, 0x4247, 0x7447, 0x0458
    .word 0xffff, 0x0358, 0x0569, 0x057a, 0x068b, 0x0247, 0x3447, 0x4358
    .word 0xffff, 0x0358, 0x4469, 0x057a, 0x068b, 0x0247, 0x3447, 0x6358
    .word 0xffff, 0x0358, 0x0469, 0x057a, 0x068b, 0x0247, 0x7347, 0x6358
    .word 0xffff, 0x0358, 0x0469, 0x057a, 0x068b, 0x0247, 0x3347, 0x2358
    .word 0xffff, 0x0358, 0x0469, 0x057a, 0x068b, 0x0247, 0x3347, 0x2358
    .word 0xffff, 0x0358, 0x0469, 0x057a, 0x068b, 0x0247, 0x7247, 0x0358
sunset_palette_400:
    .word 0xffff, 0x2345, 0x5466, 0x2678, 0x289a, 0x2555, 0x3777, 0x3999
    .word 0xffff, 0x2345, 0x5466, 0x2678, 0x289a, 0x2555, 0x3777, 0x3999
    .word 0xffff, 0x2345, 0x5466, 0x2678, 0x289a, 0x2555, 0x3777, 0x3999
    .word 0xffff, 0x2345, 0x4467, 0x3678, 0x389a, 0x3555, 0x2778, 0x299a
    .word 0xffff, 0x2345, 0x4467, 0x3678, 0x389a, 0x3555, 0x2778, 0x299a
    .word 0xffff, 0x2345, 0x4467, 0x3678, 0x389a, 0x3555, 0x2778, 0x299a
    .word 0xffff, 0x2345, 0x2457, 0x3678, 0x389a, 0x2556, 0x3778, 0x399a
    .word 0xffff, 0x2345, 0x2457, 0x3678, 0x389a, 0x2556, 0x3778, 0x399a
    .word 0xffff, 0x2345, 0x2457, 0x3678, 0x389a, 0x2556, 0x3778, 0x399a
    .word 0xffff, 0x2345, 0x2457, 0x2679, 0x289b, 0x7456, 0x6679, 0x689b
    .word 0xffff, 0x2345, 0x2457, 0x2679, 0x289b, 0x7456, 0x6679, 0x689b
    .word 0xffff, 0x2345, 0x2457, 0x2679, 0x289b, 0x3456, 0x6679, 0x689b
    .word 0xffff, 0x2345, 0x0457, 0x0679, 0x089b, 0x6357, 0x2679, 0x289b
    .word 0xffff, 0x2345, 0x0457, 0x0679, 0x089b, 0x6357, 0x2679, 0x289b
    .word 0xffff, 0x2345, 0x0457, 0x0679, 0x089b, 0x6357, 0x2679, 0x289b
    .word 0xffff, 0x2345, 0x0457, 0x4579, 0x479b, 0x2357, 0x6579, 0x679b
    .word 0xffff, 0x2345, 0x0457, 0x4579, 0x479b, 0x2357, 0x6579, 0x679b
    .word 0xffff, 0x2345, 0x0457, 0x4579, 0x479b, 0x2357, 0x6579, 0x679b
    .word 0xffff, 0x2345, 0x0457, 0x0579, 0x079b, 0x2357, 0x2579, 0x279b
    .word 0xffff, 0x2345, 0x4357, 0x0579, 0x079b, 0x2357, 0x2579, 0x279b
    .word 0xffff, 0x2345, 0x0357, 0x0579, 0x079b, 0x2357, 0x2579, 0x279b
sunset_palette_5d0:
    .word 0x4ea8, 0x4ea8, 0x4ea8, 0x4ea8, 0x4ea8, 0x4ea8, 0x4ea8, 0x4ea8
    .word 0x5ea8, 0x5ea8, 0x5ea8, 0x5ea8, 0x5ea8, 0x5ea8, 0x5ea8, 0x5ea8
    .word 0x1ea8, 0x1ea8, 0x1ea8, 0x1ea8, 0x1ea8, 0x1ea8, 0x1ea8, 0x1ea8
    .word 0x6d99, 0x6d99, 0x6d99, 0x6d99, 0x6d99, 0x6d99, 0x6d99, 0x6d99
    .word 0x7d99, 0x7d99, 0x7d99, 0x7d99, 0x7d99, 0x7d99, 0x7d99, 0x7d99
    .word 0x3d99, 0x3d99, 0x3d99, 0x3d99, 0x3d99, 0x3d99, 0x3d99, 0x3d99
    .word 0x6c9a, 0x6c9a, 0x6c9a, 0x6c9a, 0x6c9a, 0x6c9a, 0x6c9a, 0x6c9a
    .word 0x7c9a, 0x7c9a, 0x7c9a, 0x7c9a, 0x7c9a, 0x7c9a, 0x7c9a, 0x7c9a
    .word 0x3c9a, 0x3c9a, 0x3c9a, 0x3c9a, 0x3c9a, 0x3c9a, 0x3c9a, 0x3c9a
    .word 0x6b9b, 0x6b9b, 0x6b9b, 0x6b9b, 0x6b9b, 0x6b9b, 0x6b9b, 0x6b9b
    .word 0x7b9b, 0x7b9b, 0x7b9b, 0x7b9b, 0x7b9b, 0x7b9b, 0x7b9b, 0x7b9b
    .word 0x3b9b, 0x3b9b, 0x3b9b, 0x3b9b, 0x3b9b, 0x3b9b, 0x3b9b, 0x3b9b
    .word 0x4a9c, 0x6a9c, 0x4a9c, 0x4a9c, 0x4a9c, 0x4a9c, 0x4a9c, 0x4a9c
    .word 0x5a9c, 0x7a9c, 0x5a9c, 0x5a9c, 0x5a9c, 0x5a9c, 0x5a9c, 0x5a9c
    .word 0x1a9c, 0x3a9c, 0x1a9c, 0x1a9c, 0x1a9c, 0x1a9c, 0x1a9c, 0x1a9c
    .word 0x499d, 0x499d, 0x499d, 0x499d, 0x499d, 0x499d, 0x499d, 0x499d
    .word 0x199d, 0x199d, 0x199d, 0x199d, 0x199d, 0x199d, 0x199d, 0x199d
    .word 0x589d, 0x589d, 0x589d, 0x589d, 0x589d, 0x589d, 0x589d, 0x589d
    .word 0x479e, 0x479e, 0x479e, 0x479e, 0x479e, 0x479e, 0x479e, 0x479e
    .word 0x179e, 0x179e, 0x179e, 0x179e, 0x179e, 0x179e, 0x179e, 0x179e
    .word 0x569e, 0x569e, 0x569e, 0x569e, 0x569e, 0x569e, 0x569e, 0x569e
sunset_palette_5a0:
    .word 0x4ea8, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x5ea8, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x1ea8, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x6d99, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x7d99, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x3d99, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x6c9a, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x7c9a, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x3c9a, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x6b9b, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x7b9b, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x3b9b, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x4a9c, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x5a9c, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x1a9c, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x499d, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x199d, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x589d, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x479e, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x179e, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788
    .word 0x569e, 0x0c98, 0x1997, 0x2697, 0x2485, 0x0566, 0x0677, 0x7788

    .equ game_flags, 0xffffec26
    .equ scroll_lock, 0xffffecc9
    .equ magic_active, 0xffffec9f
    .equ camera_y, 0xffffed36
    .equ background_y, 0xffffed2c
    .equ camera_filter, 0xffffed30
    .equ go_arrow_y, 64
    .equ stage_clear_flag, 5
    .equ scripted_scroll_flag, 6
    .equ first_scrolling_area, 1
    .equ last_scrolling_area, 4
    .equ independent_background_area, 3
    .equ gameplay_camera_return, 0x1248

    .section .camera,"ax"
publish_camera:
    cmpi.l #gameplay_camera_return,4(%sp)
    bne.w reset_camera
    tst.b camp_active.w
    bne.s reset_camera
    btst #stage_clear_flag,game_flags.w
    bne.s reset_camera
    btst #scripted_scroll_flag,game_flags.w
    bne.s reset_camera
    tst.b scroll_lock.w
    bne.s reset_camera
    cmpi.b #first_scrolling_area,area.w
    blo.s reset_camera
    cmpi.b #last_scrolling_area,area.w
    bhi.s reset_camera
    cmpi.b #independent_background_area,area.w
    beq.s reset_camera

    movem.l %d2-%d3,-(%sp)
    move.w camera_y.w,%d2
    subi.w #camera_origin,%d2
    move.w %d2,%d3
    lsl.w #4,%d3
    tst.w camera_filter.w
    beq.s save_camera
    tst.b magic_active.w
    beq.s ease_camera
    move.w camera_filter.w,%d3
    bra.s render_camera

ease_camera:
    sub.w camera_filter.w,%d3
    bmi.s ease_up
    addq.w #7,%d3
    lsr.w #3,%d3
    bra.s apply_step

ease_up:
    neg.w %d3
    addq.w #7,%d3
    lsr.w #3,%d3
    neg.w %d3

apply_step:
    add.w camera_filter.w,%d3

save_camera:
    move.w %d3,camera_filter.w

render_camera:
    addq.w #8,%d3
    lsr.w #4,%d3
    sub.w %d2,%d3
    add.w %d3,%d0
    add.w %d3,%d1
    movem.l (%sp)+,%d2-%d3
    bra.s store_camera

reset_camera:
    clr.w camera_filter.w

store_camera:
    move.w %d0,foreground_y.w
    move.w %d1,background_y.w
    rts

    .org 0x100,0xff
position_go_arrow:
    move.w camera_filter.w,%d0
    beq.s stock_arrow_y
    addq.w #8,%d0
    lsr.w #4,%d0
    addi.w #camera_origin+go_arrow_y,%d0
    rts

stock_arrow_y:
    move.w camera_y.w,%d0
    addi.w #go_arrow_y,%d0
    rts

    .org 0x1fe,0xff
service_checksum_balance:
    .word 0x9c52


    .equ update_actors, 0x3cc8
    .equ tile_bank_register, 0x1f2000
    .equ shadow_count, 0xffffe800
    .equ shadow_pending, shadow_count+1
    .equ shadow_vblank_tag, shadow_count+2
    .equ shadow_positions, shadow_count+4
    .equ vblank_seen, 0xffffec1c
    .equ player_one, 0xffffc000
    .equ player_two, 0xffffc200
    .equ player_one_active, 0xffffec28
    .equ player_two_active, 0xffffec29
    .equ first_enemy, 0xffffc400
    .equ enemy_stride, 0x100
    .equ enemy_count, 16
    .equ fighter_x, 0x2c
    .equ fighter_depth, 0x30
    .equ fighter_floor, 0x54
    .equ fighter_collision, 0x73
    .equ combat_target, 4
    .equ thief_update, 0x18014
    .equ sprite_x_bias, 0xffffecf8
    .equ foreground_x, 0xffffed20
    .equ first_sprite_group, 0xffffea00
    .equ later_sprite_groups, 0xffffea80
    .equ ordered_sprite_count, 0xffffe602
    .equ sprites_before_terminator, last_sprite_offset/sprite_entry_size
    .equ shadow_width, 24
    .equ shadow_height, 8
    .equ shadow_pitch, 7
    .equ shadow_bank, 3
    .equ shadow_address, 0xff40-shadow_pitch
    .equ shadow_priority_palette, 0xf000+shadow_bank*0x100+0xbf
    .equ screen_sprite_origin, 184
    .equ screen_width, 320
    .equ screen_height, 224

    .section .shadows,"ax"
upload_shadows:
    moveq #0,%d0
    move.b shadow_count.w,%d0
    beq.s resume_vblank
    clr.b shadow_count.w
    move.w shadow_vblank_tag.w,%d1
    cmp.w (vblank_count+2).w,%d1
    bne.s resume_vblank
    cmpi.w #2+enemy_count,%d0
    bhi.s resume_vblank
    subq.w #1,%d0
    lea shadow_positions.w,%a0
    move.l #shadow_pitch*0x10000+shadow_address,%d1
    move.l #shadow_priority_palette*0x10000,%d2

upload_shadow:
    move.l (%a0)+,(%a2)+
    move.l %d1,(%a2)+
    move.l %d2,(%a2)+
    addq.l #4,%a2
    dbra %d0,upload_shadow

resume_vblank:
    lea tile_bank_register.l,%a0
    rts

    .org 0x60,0xff
update_actors_and_shadows:
    st shadow_pending.w
    jmp update_actors.l

    .org 0x80,0xff
prepare_shadows_at_vblank_wait:
    clr.b vblank_seen.w
    tst.b shadow_pending.w
    beq.w finish_shadow_wait
    clr.b shadow_pending.w
    clr.b shadow_count.w
    tst.b vblank_seen.w
    bne.w finish_shadow_wait
    btst #0,game_flags.w
    bne.w finish_shadow_wait
    move.w (vblank_count+2).w,shadow_vblank_tag.w
    move.w %sr,-(%sp)
    movem.l %d0-%d7/%a0-%a3,-(%sp)
    lea shadow_positions.w,%a1

    move.w sprite_x_bias.w,%d4
    add.w foreground_x.w,%d4
    addi.w #192-camera_origin-shadow_width/2,%d4
    move.w sprite_y_bias.w,%d5
    sub.w foreground_y.w,%d5
    subi.w #camera_origin+shadow_height/2,%d5

    btst #0,player_one_active.w
    beq.s second_player_shadow
    lea player_one.w,%a0
    bsr.s queue_visible_shadow

second_player_shadow:
    btst #0,player_two_active.w
    beq.s enemy_shadows
    lea player_two.w,%a0
    bsr.s queue_visible_shadow

enemy_shadows:
    lea first_enemy.w,%a0
    moveq #enemy_count-1,%d7

check_enemy_shadow:
    tst.b vblank_seen.w
    bne.s restore_shadow_registers
    move.b actor_flags(%a0),%d0
    andi.b #0x88,%d0
    cmpi.b #0x88,%d0
    bne.s next_enemy_shadow
    btst #combat_target,fighter_collision(%a0)
    bne.s enemy_shadow
    cmpi.l #thief_update,actor_update(%a0)
    bne.s next_enemy_shadow

enemy_shadow:
    bsr.s queue_shadow

next_enemy_shadow:
    lea enemy_stride(%a0),%a0
    dbra %d7,check_enemy_shadow
    move.w %a1,%d6
    subi.w #shadow_positions&0xffff,%d6
    beq.s restore_shadow_registers
    lsr.w #2,%d6
    bsr.s limit_shadow_count

restore_shadow_registers:
    movem.l (%sp)+,%d0-%d7/%a0-%a3
    move.w (%sp)+,%ccr
finish_shadow_wait:
    rts

queue_visible_shadow:
    move.b actor_flags(%a0),%d0
    andi.b #0x88,%d0
    cmpi.b #0x88,%d0
    bne.s skip_shadow

queue_shadow:
    move.w fighter_x(%a0),%d0
    add.w %d4,%d0
    cmpi.w #screen_sprite_origin-shadow_width+1,%d0
    blo.s skip_shadow
    cmpi.w #screen_sprite_origin+screen_width,%d0
    bhs.s skip_shadow

    move.w fighter_depth(%a0),%d1
    subi.w #camera_origin,%d1
    move.w %d1,%d2
    asr.w #2,%d2
    sub.w %d2,%d1
    add.w fighter_floor(%a0),%d1
    add.w %d5,%d1
    cmpi.w #screen_height-shadow_height,%d1
    bhi.s skip_shadow

    move.w %d1,%d2
    addq.w #shadow_height,%d2
    lsl.w #8,%d2
    or.w %d1,%d2
    move.w %d2,(%a1)+
    move.w %d0,(%a1)+

skip_shadow:
    rts

limit_shadow_count:
    move.w ordered_sprite_count.w,%d3
    addq.w #1,%d3
    moveq #-1,%d2
    lea first_sprite_group.w,%a3
    moveq #15,%d7
    bsr.s count_sprites
    lea later_sprite_groups.w,%a3
    moveq #95,%d7
    bsr.s count_sprites

    moveq #sprites_before_terminator,%d0
    sub.w %d3,%d0
    bls.s shadow_count_ready
    cmp.w %d0,%d6
    bls.s publish_shadow_count
    move.w %d0,%d6

publish_shadow_count:
    move.b %d6,shadow_count.w
shadow_count_ready:
    rts

count_sprites:
    tst.b vblank_seen.w
    bne.s abandon_shadow_count
    cmp.l (%a3)+,%d2
    beq.s next_sprite_group_word
    move.l -4(%a3),%d0
    moveq #3,%d1

check_sprite_group_entry:
    tst.b %d0
    bmi.s next_sprite_group_entry
    addq.w #1,%d3

next_sprite_group_entry:
    lsr.l #8,%d0
    dbra %d1,check_sprite_group_entry

next_sprite_group_word:
    dbra %d7,count_sprites
    rts

abandon_shadow_count:
    move.w #sprites_before_terminator,%d3
    rts


    .equ wave_scroll_stop, 0x25e0
    .equ wave_wait_animation, 0xce4e
    .equ sea_phase, 0xffffed48
    .equ wave_scroll, 0xffffed32
    .equ camera_scroll, 0xffffed3c
    .equ normal_coordinates, 0xbd2e
    .equ continue_waves, 0xb334
    .equ hide_sprite, 0x443c
    .equ project_sprite, 0x4458

    .section .village_waves,"ax"
update_waiting_waves:
    cmpi.b #1,area.w
    bne.w update_waves
    cmpi.w #village_waves_start,wave_scroll.w
    bhs.w update_waves
    cmpi.w #wave_scroll_stop,camera_scroll.w
    bhs.w update_waves
    cmpi.l #wave_wait_animation,0x28(%a6)
    bne.w update_waves
    tst.w 0x2c(%a6)
    bne.w update_waves
    tst.b 0x23(%a6)
    bne.w update_waves
    move.b 0x0c(%a6),%d0
    andi.b #0xa0,%d0
    bne.s update_waves
    move.w sprite_x_bias.w,%d0
    add.w foreground_x.w,%d0
    addi.w #192-0x1000,%d0
    cmpi.w #-64,%d0
    bgt.s update_waves

    clr.w 0x10(%a6)
    clr.w 0x1c(%a6)
    move.w 0x30(%a6),%d0
    move.w %d0,0x14(%a6)
    move.w %d0,0x1e(%a6)
    move.w 0x34(%a6),%d0
    move.w %d0,0x20(%a6)
    move.w sea_phase.w,%d1
    add.w %d1,%d1
    add.w %d1,%d0
    move.w %d0,0x18(%a6)
    subq.b #1,0x24(%a6)
    bne.s keep_wave_delay
    move.b #2,0x24(%a6)
keep_wave_delay:
    andi.b #0xfc,(%a6)
    ori.b #2,(%a6)
    clr.w 0x2e(%a6)
    clr.w 0x36(%a6)
    move.w #1,0x06(%a6)
    bra.w clear_wave_sprite

update_waves:
    jsr normal_coordinates.l
    jmp continue_waves.l

    .org 0x100,0xff
project_visible_waves:
    move.w 0x06(%a6),%d0
    cmpi.w #1,%d0
    beq.s test_wave_bounds
    subi.w #0x1e6,%d0
    cmpi.w #2,%d0
    bhi.s draw_wave_sprite
test_wave_bounds:
    move.w 0x10(%a6),%d0
    add.w sprite_x_bias.w,%d0
    add.w foreground_x.w,%d0
    addi.w #192-0x1000,%d0
    cmpi.w #185-30,%d0
    blt.s clear_wave_sprite
    cmpi.w #512+30,%d0
    blt.s draw_wave_sprite
clear_wave_sprite:
    jmp hide_sprite.l
draw_wave_sprite:
    jmp project_sprite.l


    .equ native_clear, 0x39e8
    .equ sprite_group_words, 64
    .equ sprite_table_longs, 128

    .macro copy_sprite_entry
    moveq #0,%d0
    move.b (%a0)+,%d0
    bmi.s .Lempty\@
    lsl.w #4,%d0
    lea (%a1,%d0.w),%a3
    move.l (%a3)+,(%a2)+
    move.l (%a3)+,(%a2)+
    move.l (%a3)+,(%a2)+
    addq.l #4,%a2
.Lempty\@:
    .endm

    .section .village_sprites,"ax"
copy_sprite_group:
    cmpi.b #1,area.w
    bne.w finish_native_group
    cmpi.w #sprite_group_words-1,%d1
    bne.w finish_native_group
    move.l %d2,-(%sp)
    .rept 3
    copy_sprite_entry
    .endr
    moveq #sprite_group_words/4-2,%d2

next_group_word:
    cmpi.l #-1,(%a0)
    bne.s copy_group_word
    addq.l #4,%a0
    dbra %d2,next_group_word
    moveq #0,%d0
    move.b #-1,%d0
    bra.s finish_group

copy_group_word:
    .rept 4
    copy_sprite_entry
    .endr
    dbra %d2,next_group_word

finish_group:
    movem.l (%sp)+,%d2
    move.w #-1,%d1
    rts

copy_native_group:
    copy_sprite_entry
finish_native_group:
    dbra %d1,copy_native_group
    rts

    .org 0x100,0xff
clear_sprite_tables:
    lea first_sprite_group.w,%a0
    cmpi.b #1,area.w
    beq.s clear_both_tables
    jmp native_clear.l

clear_both_tables:
    moveq #-1,%d0
    move.w #sprite_table_longs/8-1,%d1
clear_table_block:
    .rept 8
    move.l %d0,(%a0)+
    .endr
    dbra %d1,clear_table_block
    rts
