; Double Dragon II (World): HD6309 patches for the Fast MRA.
; Assemble with lwasm --6309 --format=ihex fast-main.asm.
; CPU addresses $8000-$FFFF map to MRA offsets $20000-$27FFF
; in the fixed program ROM.

        org     $801b
        jsr     native_boot

        org     $8056
        jmp     copy_sprites

        org     $fd18
native_boot
        ; Reset has already set up S and masked IRQ/FIRQ.
        ldmd    #1
        jmp     $fe95    ; run the original startup call with the same return address

        org     $fe02
copy_sprites
        pshsw
        ldx     #$2081
        ldy     #$2800
        ldw     #$017c   ; 380 bytes
        tfm     x+,y+
        pulsw
        ldd     -2,x     ; restore the last word read by the old loop
        cmpx    #$21fd   ; restore the flags at the end of the old loop
        jmp     $8066
