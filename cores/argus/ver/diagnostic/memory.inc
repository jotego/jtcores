.macro value kind
.if eq,kind
    ld a,#0x55
.else
.if eq,kind-1
    ld a,#0xaa
.else
    ld a,l
    xor h
.if eq,kind-3
    rlca
    rlca
    rlca
    rlca
    cpl
.endif
.endif
.endif
.endm

.macro sweep base,limit,mask,kind,fail,?write,?read
    ld hl,#base
write:
    value kind
    ld (hl),a
    inc hl
    ld a,h
    cp #limit
    jr nz,write
    ld hl,#base
read:
    value kind
    ld d,a
    ld e,(hl)
    xor e
    and #mask
    jp nz,fail
    inc hl
    ld a,h
    cp #limit
    jr nz,read
.endm

.macro checkram base,limit,mask,fail
    sweep base,limit,mask,0,fail
    sweep base,limit,mask,1,fail
    sweep base,limit,mask,2,fail
    sweep base,limit,mask,3,fail
.endm
