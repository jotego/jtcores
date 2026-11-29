# Standalone DSP program. Write an advancing value to RAM and both
# serial channels so the test can check audio continuation after load.
r0=0
y=1
srta=0x10
loop:
a0=a0+y
move *r0=a0
pdx0=0
sdx=*r0
c1=0x60
left:
a1=pioc
if c1ge goto left
pdx1=0
sdx=*r0
c1=0x60
right:
a1=pioc
if c1ge goto right
goto loop
