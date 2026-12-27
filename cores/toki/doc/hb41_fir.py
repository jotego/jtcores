#!/usr/bin/env python3
import sys
import numpy as np
from scipy import signal

FS = 192000
TAPS = 127
DEN = [1.88235e-13, 6.6699e-9, 1.964e-4, 1.0]

def fir_coefficients():
    b, a = signal.bilinear([1.0], DEN, FS)
    impulse = np.zeros(TAPS)
    impulse[0] = 1.0
    coeff = signal.lfilter(b, a, impulse)
    tail = 1.0 - coeff.sum()
    weights = np.arange(1, TAPS + 1)
    return coeff + tail * weights / weights.sum()

def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "fir_hb41_oki.csv"
    with open(out, "w") as f:
        for c in fir_coefficients():
            f.write(f"{c:.18g}\n")

if __name__ == "__main__":
    main()
