.module main
.include "memory.inc"
.area CODE (ABS)
packet = 0xe000
errors = packet+2
irqs = packet+3
banks = packet+4
failure = packet+5
checksums = packet+9
page = packet+21
frames = packet+22
inputs = packet+23
since = 0xe020
previous = 0xe021
manual = 0xe022
source = 0xe023
target = 0xe025
pending = 0xe027
ticks = 0xe028
report = 0xe800

.org 0
    di
    jp boot
.org 8
    jp mid
.org 0x10
    jp vertical
.org 0x38
    jp unexpected
.org 0x66
    retn

.macro copyblock src,dst,count
    ld hl,#src
    ld de,#dst
    ld bc,#count
    ldir
.endm

.macro zero base,count
    xor a
    ld (#base),a
    copyblock base,base+1,count-1
.endm

.macro ink dst,char
    ld a,#char
    ld (dst),a
    ld a,#1
    ld (dst+1),a
.endm

.macro digit dst,reg
    ld a,reg
    and #15
    add a,#0x90
    daa
    adc a,#0x40
    daa
    ld (dst),a
    ld a,#1
    ld (dst+1),a
.endm

.macro bytehex dst,reg
    ld a,reg
    rrca
    rrca
    rrca
    rrca
    ld b,a
    digit dst,b
    digit dst+2,reg
.endm

.macro vram base,limit,mask,bitnum,result,?bad,?done
    checkram base,limit,mask,bad
    ld hl,#result
    call ok
    jr done
bad:
    ld c,#bitnum
    ld ix,#result
    call failed
done:
.endm

.org 0x100
boot:
    xor a
    ld (0xc201),a
    ld (0xc30c),a
    checkram 0xe000,0x00,0xff,fatal
    zero 0xe000,8192
    ld sp,#0xfff0
    ld hl,#0x01a7
    ld (packet),hl
    copyblock screens,report,2048
    ld hl,#main_result
    call ok
    vram 0xd000,0xd8,0xff,2,text_result
    vram 0xd800,0xe0,0xff,4,bg_result
    vram 0xc400,0xc5,0xff,8,obj_result
    vram 0xc800,0xcc,0xff,16,low_result
    vram 0xcc00,0xd0,0xf0,32,high_result
    call initvideo
    copyblock report,0xd000,2048
    ld ix,#checksums
    ld iy,#bank_result
    ld a,#0
bankloop:
    push af
    ld (0xc202),a
    ld hl,#0x8000
    ld de,#0xffff
nextbyte:
    call crcbyte
    bit 6,h
    jr z,nextbyte
    ld 0(ix),e
    ld 1(ix),d
    inc ix
    inc ix
    pop af
    push af
    add a,a
    ld l,a
    ld h,#0
    ld bc,#expected
    add hl,bc
    ld a,(hl)
    cp e
    jr nz,badbank
    inc hl
    ld a,(hl)
    cp d
    jr nz,badbank
    push iy
    pop hl
    call ok
    jr bankdone
badbank:
    pop af
    push af
    ld b,a
    inc b
    xor a
    scf
bitmask:
    rla
    djnz bitmask
    ld hl,#banks
    or (hl)
    ld (hl),a
    ld 0(iy),#88
    ld 1(iy),#1
bankdone:
    ld bc,#6
    add iy,bc
    pop af
    inc a
    cp #6
    jr nz,bankloop
    xor a
    ld (0xc202),a
    im 0
    ei
    ld bc,#0x4000
count:
    dec bc
    ld a,b
    or c
    jr nz,count
    di
    ld a,(irqs)
    ld hl,#irq0_result
    bit 0,a
    call irqresult
    ld hl,#irq1_result
    bit 1,a
    call irqresult
    copyblock report,0xd000,2048
    call transmit
    ld a,(irqs)
    and #2
    jr z,novertical
    ei
idle:
    halt
    jr idle
novertical:
    ld b,#2
retry:
    ld hl,#0
waitirq:
    dec hl
    ld a,l
    or h
    jr nz,waitirq
    djnz retry
    call transmit
    jr novertical

crcbyte:
    ld a,(hl)
    inc hl
    xor d
    ld c,a
    ld b,#>crc_hi
    ld a,(bc)
    xor e
    ld d,a
    inc b
    ld a,(bc)
    ld e,a
    ret

irqresult:
    jr nz,ok
    ld (hl),#88
    inc hl
    ld (hl),#1
    ret
ok:
    ld (hl),#79
    inc hl
    ld (hl),#0
    inc hl
    ld (hl),#75
    inc hl
    ld (hl),#0
    ret

failed:
    ld a,(errors)
    or a
    jr nz,more
    ld (failure),hl
    ld (failure+2),de
more:
    or c
    ld (errors),a
    ld 0(ix),#88
    ld 1(ix),#1
    ld a,h
    call printbyte
    ld a,l
    call printbyte
    inc ix
    inc ix
    ld a,d
    call printbyte
    inc ix
    inc ix
    ld a,e
printbyte:
    push af
    rrca
    rrca
    rrca
    rrca
    call printdigit
    pop af
printdigit:
    and #15
    add a,#0x90
    daa
    adc a,#0x40
    daa
    ld 2(ix),a
    ld 3(ix),#1
    inc ix
    inc ix
    ret

initvideo:
    zero 0xc400,256
    zero 0xc800,2048
    copyblock palette,0xcb00,256
    copyblock palette+256,0xcf00,256
    ret

mid:
    push hl
    ld hl,#irqs
    set 0,(hl)
    pop hl
    ei
    reti
unexpected:
    push hl
    ld hl,#irqs
    set 7,(hl)
    pop hl
    ei
    reti
vertical:
    push af
    push hl
    push bc
    push de
    ld hl,#irqs
    set 1,(hl)
    ld hl,#frames
    inc (hl)
    ld a,(pending)
    or a
    jr z,stable
    dec a
    ld (pending),a
    ld hl,(source)
    ld de,(target)
    ld bc,#128
    ldir
    ld (source),hl
    ld (target),de
    jp finish
stable:
    ld a,(0x7c04)
    cp #1
    jr nz,buttons
    ld a,(0x7c08)
    or a
    jr z,buttons
    ld a,(0x7c0c)
    or a
    jr z,buttons
    ld a,(0x7e00)
    cp #82
    jp z,boot
    cp #65
    jr nz,choose
    xor a
    ld (manual),a
    jr advance
choose:
    sub #48
    cp #page_count
    jr nc,buttons
    ld b,a
    ld a,#1
    ld (manual),a
    ld a,b
    dec a
    ld (page),a
    jr advance
buttons:
    ld a,(0xc000)
    ld (inputs),a
    and #1
    ld c,a
    ld a,(0xc001)
    and #0x30
    or c
    cpl
    ld c,a
    ld a,(previous)
    cpl
    and c
    ld b,a
    ld a,c
    ld (previous),a
    bit 5,b
    jr z,checkhold
    xor a
    ld (manual),a
    jr advance
checkhold:
    bit 4,b
    jr z,checkstart
    ld a,#1
    ld (manual),a
checkstart:
    bit 0,b
    jr z,automatic
    ld a,#1
    ld (manual),a
    jr advance
automatic:
    ld a,(manual)
    or a
    jr nz,finish
    ld hl,#since
    inc (hl)
    ld a,(page)
    or a
    ld a,(hl)
    jr nz,shortpage
    cp #250
    jr c,finish
    jr advance
shortpage:
    cp #160
    jr c,finish
advance:
    xor a
    ld (since),a
    ld (target),a
    ld a,#0xd0
    ld (target+1),a
    ld a,#16
    ld (pending),a
    ld a,(page)
    inc a
    cp #page_count
    jr c,number
    xor a
number:
    ld (page),a
    or a
    ld hl,#report
    jr z,record
    rlca
    rlca
    rlca
    add a,#>screens
    ld h,a
    ld l,#0
record:
    ld (source),hl
finish:
    ld hl,#ticks
    inc (hl)
    ld a,(hl)
    and #31
    call z,transmit
    pop de
    pop bc
    pop hl
    pop af
    ei
    reti

transmit:
    ld a,(0x7c04)
    cp #1
    ret nz
    ld hl,#packet
    ld de,#0xffff
sum:
    call crcbyte
    ld a,l
    cp #24
    jr nz,sum
    ld (packet+24),de
    ld hl,#packet
    ld b,#26
    ld d,#0x7f
send:
    ld e,(hl)
    ld a,(de)
    inc hl
    djnz send
    ret

fatal:
    exx
    zero 0xc400,256
    zero 0xc800,2048
    copyblock palette,0xcb00,256
    copyblock palette+256,0xcf00,256
    copyblock screens,0xd000,2048
    exx
    ink main_result-0x1800,88
    bytehex main_result-0x1800+2,h
    bytehex main_result-0x1800+6,l
    bytehex main_result-0x1800+12,d
    bytehex main_result-0x1800+18,e
stop:
    ld a,(0x7c04)
    cp #1
    jr nz,stop
    ld a,(0x7fa7)
    ld a,(0x7f02)
    ld b,#0x7f
    ld c,l
    ld a,(bc)
    ld c,h
    ld a,(bc)
    ld c,e
    ld a,(bc)
    ld c,d
    ld a,(bc)
    exx
    ld bc,#0
slow:
    dec bc
    ld a,b
    or c
    jr nz,slow
    exx
    jr stop
.include "tables.inc"
