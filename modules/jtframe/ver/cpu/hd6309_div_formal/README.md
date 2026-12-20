# HD6309 DIVD and DIVQ formal checks

From this directory run `sby -f divider.sby` with SymbiYosys, Yosys with Slang and
Bitwuzla on PATH (tested with OSS CAD Suite 2026-12-19). Append `prove` or
`cover` to select one task. See `divider_cover/engine_0/trace*.vcd` for
witnesses and `divider_cover/PASS` for the mapping to cover statements.
Keep these generated files outside the adjacent simunit directory.

The only assumption is synchronous reset on the first edge. Inputs may change
on every cycle, including start while busy and reset during division.
Reset cancels the operation. A request is accepted on start while idle.
Zero divisors and out-of-range magnitudes complete on that edge. Other
divisions complete after exactly 8 (DIVD) or 16 (DIVQ) further edges.
Completion and outputs persist until reset or the next accepted request.

## Arithmetic argument

The proof uses induction over registered steps. For magnitude A and divisor
magnitude B, the high half of A initializes R and Q starts at zero. The low
half supplies the next bits from MSB to LSB. A high half >= B triggers range
overflow before iteration. Each step appends bit q to Q and consumes bit b,
checking the widened equality

    2 R + b = q B + R'       with 0 <= R' < B.

Thus if the processed prefix is Q B + R, the next prefix is
(2 Q + q) B + R'. The quotient width invariant prevents losing a bit.
After the final step this gives A = Q B + R. The assertions check this
recurrence, not a second divider or a direct end-to-end multiplication.

The remainder follows the dividend sign. When Q reaches 128 or 32768,
respectively, V is set and the magnitude is returned even for negative
quotients. N then differs between DIVD and DIVQ. The checks encode the
helper's expected result packing and flags, including these boundary cases.
They do not establish physical chip fidelity, CPU integration or MULD arithmetic.

The cover task reaches normal completion, signed overflow, range overflow
and division by zero for each opcode. Its depth bounds witness search only.
A successful k-induction proof applies to arbitrarily long runs.
