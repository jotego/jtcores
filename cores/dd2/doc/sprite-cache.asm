; Fast alternative for the World sprite CPU ROM (26ae-0.bin).
; Assemble with sdasz80 -los sprite-cache.asm and sdldz80 -i sprite-cache.rel.
; The MRA includes the assembled bytes plus the two main CPU clear hooks.
; C230-C2B0 stores the list, C2B1-C2B4 the scroll, C2B5 the output count.
; C1FF is shared with the main CPU and must be cleared before erasing sprites.
.module dd2cache
.area ROM (ABS)

.org 0x0042
    jp reset_cache

.org 0x0097
    jp render_batch

.org 0x0260
    ; Extract the two high bits of B without six shifts.
    ld a,b
    rlca
    rlca
    and #3
    jp 0x026d

.org 0x0346
    jp emit_sprite

.org 0xb999
render_batch:
    ; The original starts with zero sprites. Its other entry cases
    ; and short lists always go through the renderer.
    ld a,(0xc1fd)
    or a
    jp nz,bypass
    ld a,(0xc000)
    cp #0x41
    jr c,bypass
    ; Bigger batches have too little time left to absorb a miss.
    cp #0x62
    jr nc,bypass
    ; A list ends at 1 + 8 times the descriptor count.
    and #7
    dec a
    jr nz,bypass

    ; A main CPU clear may invalidate the shared output while holding the bus.
    ld a,(0xc1ff)
    or a
    jr z,miss
    ld hl,(0xc1f9)
    ld de,(0xc2b1)
    sbc hl,de
    jr nz,miss
    ld hl,(0xc1fb)
    ld de,(0xc2b3)
    sbc hl,de
    jr nz,miss
    ld a,(0xc000)
    ld hl,#0xc230
    cp (hl)
    jr nz,miss
    dec a
    ld b,a
    inc l
    ld de,#0xc001
compare:
    ld a,(de)
    cp (hl)
    jr nz,miss
    inc e
    inc l
    djnz compare

    ld a,(0xc1ff)
    or a
    jr z,miss
    ld a,(0xc2b5)
    ld (0xc1fd),a
    xor a
    ld (0xc000),a
    ret

miss:
    ld a,(0xc000)
    ld c,a
    ld b,#0
    ld hl,#0xc000
    ld de,#0xc230
    ldir
    ld hl,(0xc1f9)
    ld (0xc2b1),hl
    ld hl,(0xc1fb)
    ld (0xc2b3),hl
    ; Mark the output before rendering so a concurrent main CPU clear
    ; can invalidate it. Never set the flag again after the render.
    ld a,#1
    ld (0xc1ff),a
    ld hl,#0xc001
    call 0x009a
    ld a,(0xc1fd)
    ld (0xc2b5),a
    ret

bypass:
    xor a
    ld (0xc1ff),a
    ld hl,#0xc001
    jp 0x009a

reset_cache:
    ld (0xc226),a
    ld (0xc1ff),a
    jp 0x0045

.org 0xba40
emit_sprite:
    ; Append the five bytes of the prepared sprite and advance the output pointer.
    ld de,(0xc20a)
    ld hl,#0xc221
    ld bc,#5
    ldi
    ldi
    ldi
    ldi
    ldi
    ld (0xc20a),de
    ld hl,(0xc208)

    ; Keep the original render limit and pose-loop exit conditions.
    ld a,(0xc1fd)
    inc a
    ld (0xc1fd),a
    cp #75
    ret nc
    ld a,(0xc213)
    dec a
    ld (0xc213),a
    ret z
    jp 0x0215
