# Argus color arithmetic

The three combinational paths start at the palette SRAM outputs and the object color registers. They end at the D inputs of IC162 and IC163. The module numbers the lanes by adder. The current schematic routes bits 3–0 to green on J3.7, bits 7–4 to red on J3.6 and bits 11–8 to blue on J3.F. The FPGA displays those same lanes as blue, green and red respectively. All twelve register inputs and twelve feeds from the registers to the DAC resistors have continuity readings. The discrepancy between the J3 pinout and the displayed colors remains under investigation.

Run `ver/boot/control_netlist.py` with Python, the combined Argus KiCad XML netlist and `--video` to check the palette selects and each path from SRAM to J3. This checks schematic connectivity independently of color names.

Continuity checks place Q10, Q11 and Q8 from IC102 pins 12, 6 and 15 on IC103 pins 1, 4 and 9 respectively. Pins 2 and 5 share OEN with pins 13 and 10. The arithmetic test alone cannot distinguish swapped AND or XOR inputs. The pin checks also constrain the IC117 and IC104/118 input order. Probe notes place IC102 pin 5 at IC117 pin 1 and IC117 pin 3 at IC118 pin 1. Continuity checks confirmed the six companion connections at IC117 pins 2, 4 and 5, IC104 pins 1 and 2, and IC118 pin 2. Six open readings exclude the previous green input assignments. Six direct measurements confirmed the revised order at IC91 pins 1, 2, 4 and 5 and IC92 pins 1 and 2. IC104 pin 11 and IC118 pin 8 reach IC160 pin 2 and IC161 pin 15 respectively.

| Bits | Adder | Background, low bit first | Object magnitude | Subtract | Output register D pins |
| --- | --- | --- | --- | --- | --- |
| 3–0 | IC159 | IC80 pins 14–17 | IC90 pins 16, 5, 19, 2 | IC90 pin 15 | IC162 pins 3, 4, 6, 14 |
| 7–4 | IC160 | IC94 pins 9, 10, 11, 13 | IC102 pins 15, 9, 12, 6 | IC90 pin 9 | IC162 pins 13, 11 and IC163 pins 3, 4 |
| 11–8 | IC161 | IC94 pins 14–17 | IC102 pins 16, 5, 19, 2 | IC90 pin 12 | IC163 pins 6, 14, 13, 11 |

IC77 pin 8 enables the background operand. IC76 pin 6 enables the object magnitude. With both enabled the arithmetic adds or subtracts the magnitude from the background. Disabling an operand makes its value zero. Subtraction clips at zero. On addition with carry the XOR gates invert all four sum bits. A sum of 18 therefore produces 13. The wiring around the carry gates still includes inferred connections. This result is a prediction to check on the PCB.

Run `cores/argus/ver/colmix/gates.sh` from the repository root. It exports the video project, follows the connected gates and compares all 2²⁹ input combinations with the RTL. Before simulation, the netlist check verifies four distinct text palette lines from IC28 to IC68 and separate write strobes from IC123.3 to IC80.21 and IC123.11 to IC94.21. The shorter simunit test uses integer arithmetic and covers 2,048 cases per lane. Neither test establishes where the enable signals originate, which CPU byte selects each memory, nor the timing of the final register and DAC.
