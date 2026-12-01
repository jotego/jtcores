# jtpole_steer unit test

ROM-free test of the steering converter with a model of the 53XX (mode 0
counts the rising edges of R0, up while R4 is high): direction of the dial
quadrature and the D-pad (right counts up, as MAME's dial), the D-pad rate,
a short press and a reversal that arrives while a pulse is high (the pulse
ends first, no unit is lost).

No pulse starts while `run` is low (pause), and turns made during the pause
are lost. A 53XX reset (`clr`) drops the pending units.
