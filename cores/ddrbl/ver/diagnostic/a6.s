ymreg   equ $1000
ymdata  equ $1001
vdata   equ $3000
active  equ $f804
queued  equ $f808
ready   equ $f80c
receive equ $fa00
markers equ $fb00
pause   equ 10

delay   macro ticks
        ldx #ticks
spin    leax -1,x
        bne spin
        endm

select  macro index
        lda #index
        sta ymreg
        delay 8
        endm

writeym macro index,value
        select index
        lda #value
        sta ymdata
        delay 8
        endm

event   macro code
        lda active
        cmpa #1
        bne skip
        ldx #markers+code
        abx
        lda ,x
skip
        endm

poll    macro
        lda active
        cmpa #1
        bne done
        tst queued
        beq done
        tst ready
        beq done
        lda receive
        ldb #pause
        cmpa #'S'
        beq change
        incb
        cmpa #'A'
        beq change
        incb
        cmpa #'B'
        beq change
        incb
        cmpa #'C'
        beq change
        incb
        cmpa #'F'
        beq change
        incb
        cmpa #'G'
        beq change
numeric suba #'0'
        cmpa #9
        bhi done
        tfr a,b
change  lbra silence
done
        endm

        org $8000
boot    orcc #$50
        writeym 14,$c0
        clrb
silence writeym 7,$7f
        writeym 8,0
        writeym 9,0
        writeym 10,0
        writeym $28,0
        writeym $28,1
        writeym $28,2
        tfr d,u
        ldb #$40
mutefm  stb ymreg
        delay 8
        lda #$7f
        sta ymdata
        delay 8
        incb
        tfr b,a
        anda #3
        cmpa #3
        bne mutefm
        incb
        cmpb #$50
        blo mutefm
        tfr u,d

resetvlm
        writeym 14,$c0
        delay 300
        cmpb #pause
        lblo play
        lbhi tone
halted  event $40
        delay 20000
        poll
        lbra halted

play    clra
        sta vdata
        lda #$40
        sta ymdata
        delay 100
        clra
        sta ymdata
        delay 200
        tfr b,a
        lsla
        sta vdata
        delay 16
        event $10
        lda #$20
        sta ymdata
        delay 16
        select 15
        ldy #800
waiton  lda ymdata
        bita #1
        bne started
        leay -1,y
        bne waiton
        event $50
        lbra retry

started select 14
        lda #$80
        sta ymdata
        delay 16
        select 15
        event $20
        ldy #1500
playing delay 1000
        poll
        lda ymdata
        bita #1
        beq ended
        leay -1,y
        lbeq stuck
        tfr d,u
        tfr y,d
        andb #31
        tfr u,d
        bne quiet
        event $70
quiet   lbra playing

stuck   event $60
retry   writeym 14,$c0
        bra gap
ended   event $30
gap     ldy #100
rest    delay 1000
        poll
        leay -1,y
        lbne rest
        lbra resetvlm

operator macro offset
        writeym $30+offset,1
        writeym $40+offset,0
        writeym $50+offset,$1f
        writeym $60+offset,0
        writeym $70+offset,0
        writeym $80+offset,$0f
        writeym $90+offset,0
        endm

tone    delay 4000
        cmpb #14
        bhs fm
        tfr b,a
        suba #11
        lsla
        sta ymreg
        delay 8
        lda #224
        sta ymdata
        delay 8
        tfr b,a
        suba #11
        lsla
        inca
        sta ymreg
        delay 8
        clra
        sta ymdata
        delay 8
        writeym 7,$78
        tfr b,a
        suba #3
        sta ymreg
        delay 8
        lda #15
        sta ymdata
        lbra hold

fm      writeym $b0,7
        operator 0
        operator 4
        operator 8
        operator 12
        writeym $a4,$2a
        writeym $a0,$90
        select $28
        lda #$80
        cmpb #14
        beq keyon
        lda #$f0
keyon   sta ymdata
hold    event $80
        delay 20000
        poll
        lbra hold

        org $fff0
        fdb boot,boot,boot,boot,boot,boot,boot,boot
