; Mailbox of the jtpole bus bench (ver/bus/test.v). Writes to F400-F40F go
; through the shared bus (A15=1) but select nothing on the board; the bench
; snoops them.
MB_RESULT   equ 0F400h      ; 600Dh pass, 0BADxh fail
MB_INFO     equ 0F402h      ; extra data for a failure (address)
MB_MARK     equ 0F404h      ; timing markers
MB_COUNT    equ 0F406h      ; counters
NVIEN       equ 6000h       ; private NVI enable latch, D0
