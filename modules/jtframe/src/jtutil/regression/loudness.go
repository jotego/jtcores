/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"encoding/binary"
	"math"
)

// Loudness follows ITU-R BS.1770-4: K-weighted mean square power over 400 ms
// blocks taken every 100 ms. A block above -70 LUFS is audible. Integrated
// loudness averages the audible blocks within 10 LU of their own average, so
// silent stretches leave it unchanged. A capture with fewer audible blocks
// than audio_min_audible proves nothing about the sound and is rejected,
// like a capture of blank frames
const (
	audio_gate        = -70.0
	audio_rel_gate    = -10.0
	audio_min_audible = 0.10
)

type loudness struct {
	blocks, audible int
	lufs            float64 // NaN without audible blocks
	peak            float64 // sample peak in dBFS, -Inf for silence
}

func (l loudness) audible_ratio() float64 {
	if l.blocks == 0 {
		return 0
	}
	return float64(l.audible) / float64(l.blocks)
}

type biquad struct{ b0, b1, b2, a1, a2, z1, z2 float64 }

func (q *biquad) step(x float64) float64 {
	y := q.b0*x + q.z1
	q.z1 = q.b1*x - q.a1*y + q.z2
	q.z2 = q.b2*x - q.a2*y
	return y
}

// k_weighting designs the BS.1770 pre-filter and RLB high-pass for any rate,
// the same analogue prototypes that give the standard's 48 kHz coefficients
func k_weighting(rate float64) (shelf, hipass biquad) {
	k := math.Tan(math.Pi * 1681.974450955533 / rate)
	q := 0.7071752369554196
	vh := math.Pow(10, 3.999843853973347/20)
	vb := math.Pow(vh, 0.4996667741545416)
	a0 := 1 + k/q + k*k
	shelf = biquad{b0: (vh + vb*k/q + k*k) / a0, b1: 2 * (k*k - vh) / a0, b2: (vh - vb*k/q + k*k) / a0,
		a1: 2 * (k*k - 1) / a0, a2: (1 - k/q + k*k) / a0}
	k = math.Tan(math.Pi * 38.13547087602444 / rate)
	q = 0.5003270373238773
	a0 = 1 + k/q + k*k
	hipass = biquad{b0: 1, b1: -2, b2: 1, a1: 2 * (k*k - 1) / a0, a2: (1 - k/q + k*k) / a0}
	return
}

func block_lufs(power float64) float64 { return -0.691 + 10*math.Log10(power) }

// measure_loudness of 16-bit stereo samples, left first. A capture shorter
// than one block is measured as a single block
func measure_loudness(pcm []byte, rate int) loudness {
	n := len(pcm) / 4
	var filt [2][2]biquad
	for ch := range filt {
		filt[ch][0], filt[ch][1] = k_weighting(float64(rate))
	}
	acc := make([]float64, n+1)
	top := 0.0
	for i := 0; i < n; i++ {
		p := 0.0
		for ch := 0; ch < 2; ch++ {
			x := float64(int16(binary.LittleEndian.Uint16(pcm[4*i+2*ch:]))) / 32768
			top = math.Max(top, math.Abs(x))
			y := filt[ch][1].step(filt[ch][0].step(x))
			p += y * y
		}
		acc[i+1] = acc[i] + p
	}
	blk, hop := rate*4/10, rate/10
	if n < blk {
		blk = n
	}
	l := loudness{lufs: math.NaN(), peak: 20 * math.Log10(top)}
	if blk == 0 {
		return l
	}
	var powers []float64
	for s := 0; s+blk <= n; s += hop {
		l.blocks++
		if p := (acc[s+blk] - acc[s]) / float64(blk); p > 0 && block_lufs(p) > audio_gate {
			powers = append(powers, p)
		}
	}
	l.audible = len(powers)
	if l.audible == 0 {
		return l
	}
	mean := func(min float64) float64 {
		sum, cnt := 0.0, 0
		for _, p := range powers {
			if block_lufs(p) > min {
				sum += p
				cnt++
			}
		}
		return sum / float64(cnt)
	}
	l.lufs = block_lufs(mean(block_lufs(mean(audio_gate)) + audio_rel_gate))
	return l
}
