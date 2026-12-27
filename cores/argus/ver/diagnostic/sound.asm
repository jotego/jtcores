.module sound
.include "memory.inc"
.area CODE (ABS)
.org 0
    di
    jp boot
.org 0x100
boot:
    checkram 0x8000,0x88,0xff,bad
    ld hl,#0
    ld de,#0
    ld a,#1
    jr start
bad:
    ld a,#8
start:
    exx
    ld c,a
    ld hl,#0
report:
    ld a,(0xc000)
    ld e,a
    ld d,c
delay:
    ld b,#0
wait:
    djnz wait
    dec d
    jr nz,delay
    inc hl
    ld a,h
    and #1
    or l
    jr nz,report
    ld a,(0x3c04)
    cp #1
    jr nz,report
    ld a,(0x3fa7)
    ld a,(0x3f03)
    ld b,#0x3f
    ld a,(bc)
    exx
    ld b,#0x3f
    ld c,l
    ld a,(bc)
    ld c,h
    ld a,(bc)
    ld c,e
    ld a,(bc)
    ld c,d
    ld a,(bc)
    exx
    ld d,#0x3f
    ld a,(de)
    jr report
