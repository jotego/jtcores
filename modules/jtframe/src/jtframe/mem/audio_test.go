/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mem

import (
	"fmt"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

func Test_sallen_key_fir(t *testing.T) {
	const fs = 192000.0
	for _, tc := range []struct {
		name, r3, pre string
		at_fc         float64
	}{
		{"basic", "", "", 2091.5384},
		{"with R3", "5.6k", "0.5", 2957.8820},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ch := AudioCh{Name: "pcm", SallenKey: &AudioSallenKey{
				R1: "5.6k", R2: "10k", R3: tc.r3, C1: "22n", C2: "4.7n",
			}}
			dir := t.TempDir()
			if e := make_sallen_key(dir, &ch, fs); e != nil {
				t.Fatal(e)
			}
			if ch.Pre != tc.pre {
				t.Errorf("pre = %s, want %s", ch.Pre, tc.pre)
			}
			if ch.Fir != "fir_pcm.csv" {
				t.Errorf("FIR name = %s", ch.Fir)
			}
			buf, e := os.ReadFile(filepath.Join(dir, ch.Fir))
			if e != nil {
				t.Fatal(e)
			}
			lines := strings.Fields(string(buf))
			if len(lines) != 68 {
				t.Fatalf("got %d coefficients, want 68", len(lines))
			}
			coeff := make([]float64, len(lines))
			for k, line := range lines {
				coeff[k], e = strconv.ParseFloat(line, 64)
				if e != nil {
					t.Fatal(e)
				}
			}
			var dc float64
			for _, c := range coeff {
				dc += c
			}
			if math.Abs(dc-1) > 1e-10 {
				t.Errorf("DC gain = %f", dc)
			}
			r1 := must_eng(t, ch.SallenKey.R1)
			if tc.r3 != "" {
				r1 = r1 * must_eng(t, tc.r3) / (r1 + must_eng(t, tc.r3))
			}
			r2, c1, c2 := must_eng(t, ch.SallenKey.R2), must_eng(t, ch.SallenKey.C1), must_eng(t, ch.SallenKey.C2)
			for _, freq := range []float64{1000, tc.at_fc, 2 * tc.at_fc} {
				var real, imag float64
				for k, c := range coeff {
					angle := 2 * math.Pi * freq * float64(k) / fs
					real += c * math.Cos(angle)
					imag -= c * math.Sin(angle)
				}
				w := 2 * math.Pi * freq
				want := 1 / math.Hypot(1-r1*r2*c1*c2*w*w, c2*(r1+r2)*w)
				response := math.Hypot(real, imag)
				if math.Abs(response-want) > want*0.1 {
					t.Errorf("response at %.0f Hz = %f, analog stage = %f", freq, response, want)
				}
			}
		})
	}
}

func Test_sallen_key_validation(t *testing.T) {
	base := AudioSallenKey{R1: "5.6k", R2: "10k", R3: "5.6k", C1: "22n", C2: "4.7n"}
	for _, tc := range []struct {
		name string
		ch   AudioCh
		want string
	}{
		{"pre and R3", AudioCh{Name: "pcm", Pre: "0.8", SallenKey: &base}, "both pre and sallen-key R3"},
		{"missing capacitor", AudioCh{Name: "pcm", SallenKey: &AudioSallenKey{R1: "5.6k", R2: "10k", C1: "22n"}}, "must be positive"},
		{"two filters", AudioCh{Name: "pcm", Fir: "other.csv", SallenKey: &base}, "cannot be combined"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			e := make_sallen_key(t.TempDir(), &tc.ch, 192000)
			if e == nil || !strings.Contains(e.Error(), tc.want) {
				t.Errorf("got error %v, want %s", e, tc.want)
			}
		})
	}
}

func Test_sallen_key_cutoff_warning(t *testing.T) {
	for _, tc := range []struct{ name, c1 string }{
		{"low", "220n"},
		{"high", "100p"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ch := AudioCh{Name: "pcm", SallenKey: &AudioSallenKey{R1: "5.6k", R2: "10k", C1: tc.c1, C2: "4.7n"}}
			reader, writer, e := os.Pipe()
			if e != nil {
				t.Fatal(e)
			}
			old := os.Stderr
			os.Stderr = writer
			e = make_sallen_key(t.TempDir(), &ch, 192000)
			writer.Close()
			os.Stderr = old
			if e != nil {
				t.Fatal(e)
			}
			buf, e := io.ReadAll(reader)
			if e != nil {
				t.Fatal(e)
			}
			reader.Close()
			if !strings.Contains(string(buf), "outside 1-24 kHz") {
				t.Errorf("missing cutoff warning: %s", buf)
			}
		})
	}
}

func TestCalcA(t *testing.T) {
	rc := AudioRC{R: "1k", C: "159.15n"}
	const fs = float64(192000)
	const bits = 15
	var a string
	var fc int
	a, fc, _ = calc_a(rc, fs, bits, 0)
	if fc != 1000 {
		t.Errorf("Got %d expected 1000", fc)
	}
	if a != "7BE0" {
		t.Errorf("Got %s expected 7BE0", a)
	}
	rc.R = "1k"
	rc.C = "15.915n"
	a, fc, _ = calc_a(rc, fs, bits, 0)
	if fc != 10000 {
		t.Errorf("Got %d expected 10000", fc)
	}
	if a != "5BB9" {
		t.Errorf("Got %s expected 5BB9", a)
	}
	for _, tc := range []struct {
		c  string
		fc int
	}{
		{"1n", 159155},
		{"2.5n", 63662},
		{"3.31573n", 48000},
	} {
		rc.C = tc.c
		_, fc, err := calc_a(rc, fs, bits, 0)
		if fc != tc.fc || err == nil || !strings.Contains(err.Error(), "zero RC coefficient") {
			t.Errorf("c=%s: got %d Hz, %v", tc.c, fc, err)
		}
	}
	rc.C = "3.316n"
	if a, _, err := calc_a(rc, fs, bits, 0); err != nil || a == "0000" {
		t.Fatalf("valid pole just below fs/4: %s %v", a, err)
	}
}

func TestMake_rc(t *testing.T) {
	ch := AudioCh{
		RC: []AudioRC{
			{R: "1k", C: "10n"}, // 15.915 kHz
			{R: "5k", C: "10n"}, //  3.183 kHz
		},
	}
	const fs = float64(192000)
	if err := make_rc(&ch, fs); err != nil {
		t.Fatal(err)
	}
	if ch.Filters != 1 {
		t.Errorf("Expecting 1 filter, got %d", ch.Filters)
	}
	if ch.Fcut[0] != 15915 {
		t.Errorf("Expecting 15915Hz, got %d", ch.Fcut[0])
	}
	if ch.Fcut[1] != 3183 {
		t.Errorf("Expecting  3183Hz, got %d", ch.Fcut[1])
	}
	if ch.Pole != "{15'h7350,15'h4A23}" {
		t.Errorf("Wrong pole coefficients. Got %x", ch.Pole)
	}
	// different values
	ch.RC = []AudioRC{
		{R: "10k", C: "47n"},
		{R: " 1k", C: "220n"},
	}
	if err := make_rc(&ch, fs); err != nil {
		t.Fatal(err)
	}
	if ch.Filters != 1 {
		t.Errorf("Expecting 1 filter, got %d", ch.Filters)
	}
	if ch.Fcut[0] != 339 {
		t.Errorf("Expecting 339Hz, got %d", ch.Fcut[0])
	}
	if ch.Fcut[1] != 723 {
		t.Errorf("Expecting 723Hz, got %d", ch.Fcut[1])
	}
	if strings.Index(ch.Pole, "-") != -1 {
		t.Errorf("Invalid pole encoding %s", ch.Pole)
	}
	t.Logf("ch.Pole=%s", ch.Pole)
}

func TestZeroAudioPoles(t *testing.T) {
	bad := AudioRC{R: "10k", C: "47p"}
	good := AudioRC{R: "1k", C: "10n"}
	bypass := AudioRC{R: "0", C: "0"}
	ch := AudioCh{Name: "vlm", RC: []AudioRC{bad, {R: "2.5k", C: "1n"}}}
	err := make_rc(&ch, 192000)
	for _, want := range []string{"vlm rc[0]", "338628 Hz", "vlm rc[1]", "63662 Hz"} {
		if err == nil || !strings.Contains(err.Error(), want) {
			t.Fatalf("missing %q in %v", want, err)
		}
	}
	for _, rc := range []AudioRC{bad, {R: "1k"}, {R: "0", C: "10n"}, {R: "1rout", C: "10n"}} {
		if err := fill_global_pole(&Audio{RC: rc}, 192000); err == nil || !strings.Contains(err.Error(), "audio.rc") {
			t.Errorf("global rc %+v: %v", rc, err)
		}
		ch = AudioCh{Name: "pcm", Rc_en: true, RC: []AudioRC{good, bypass, good, rc}}
		if err := make_rc(&ch, 192000); err == nil || !strings.Contains(err.Error(), "pcm rc[3]") {
			t.Errorf("switched rc %+v: %v", rc, err)
		}
	}
	ch = AudioCh{Name: "pcm", Rc_en: true, RC: []AudioRC{good, bypass, bypass, good}}
	if err := make_rc(&ch, 192000); err != nil || ch.Pole != "pcm_rcen[0]?{15'h00,15'h4A23} : pcm_rcen[1]?{15'h4A23,15'h00} : 30'h0" {
		t.Fatalf("explicit bypass: %s %v", ch.Pole, err)
	}
}

func TestMixerGainRange(t *testing.T) {
	for _, tc := range []struct {
		gain  audioGain
		boost bool
		code  string
	}{
		{0, false, "80"}, {1.999, false, "FF"}, {2, true, "80"},
		{2.6, true, "A6"}, {3.999, true, "FF"}, {4, false, ""}, {-1, false, ""},
	} {
		cfg := MemConfig{Audio: Audio{Gain: tc.gain, Channels: []AudioCh{{Name: "fm", Rsum: "1k"}},
			PCB: []AudioPCB{{Rfb: "1k", Rsums: []string{"1k"}}}}}
		err := Make_audio(&cfg, "test", t.TempDir())
		if tc.code == "" {
			if err == nil || !strings.Contains(err.Error(), "audio.gain") {
				t.Errorf("gain %g: %v", tc.gain, err)
			}
			continue
		}
		a := cfg.Audio
		if err != nil || a.Boost != tc.boost || a.Channels[0].Gain != "8'h"+tc.code || a.PCB[0].Gaincfg != "48'h"+tc.code {
			t.Errorf("gain %g: boost %v, channel %s, pcb %s, err %v", tc.gain, a.Boost, a.Channels[0].Gain, a.PCB[0].Gaincfg, err)
		}
	}
}

func TestZeroAudioGain(t *testing.T) {
	for _, buf := range []string{"audio: {gain: 0}", "audio: {pcb: [{gain: 0}]}"} {
		if err := common.UnmarshalYAML([]byte(buf), &MemConfig{}); err == nil || !strings.Contains(err.Error(), "gain") {
			t.Errorf("%s: %v", buf, err)
		}
	}
	ch := []AudioCh{{Name: "fm", gain: 1}, {Name: "psg", gain: 1.0 / 128}}
	if err := normalize_channels(ch, 1, false); err != nil || ch[1].Gain != "8'h01" {
		t.Fatalf("minimum gain: %s %v", ch[1].Gain, err)
	}
	for _, v := range []float64{0, 1.0 / 129} {
		ch[1].gain = v
		if err := normalize_channels(ch, 1, false); err == nil || !strings.Contains(err.Error(), "psg") || !strings.Contains(err.Error(), "0x00") {
			t.Errorf("gain %g: %v", v, err)
		}
	}
	pcb := []AudioPCB{{Rfb: "1k", Rsums: []string{"1k", "999k"}, Pres: []float64{1, 0}}}
	if err := fill_PCB_configurations(pcb, 1); err != nil || pcb[0].Gaincfg != "48'h00_80" {
		t.Fatalf("disabled channel: %s %v", pcb[0].Gaincfg, err)
	}
	pcb[0].Pres = nil
	if err := fill_PCB_configurations(pcb, 1); err == nil || !strings.Contains(err.Error(), "audio.pcb[0]: channel 1") || !strings.Contains(err.Error(), "0x00") {
		t.Errorf("PCB gain: %v", err)
	}
	pcb[0].Pres = []float64{0, 0}
	if err := fill_PCB_configurations(pcb, 1); err == nil {
		t.Error("accepted a silent mixer")
	}
}

func TestZeroFIR(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("CORES", dir)
	cfg := filepath.Join(dir, "test", "cfg")
	if err := os.MkdirAll(cfg, 0755); err != nil {
		t.Fatal(err)
	}
	ch := AudioCh{Name: "pcm", Fir: "test.csv"}
	for _, tc := range []struct {
		data  string
		valid bool
	}{
		{"", false},
		{"0\n0.000001\n", false},
		{"0\n0.5\n-0.5\n", true},
	} {
		if err := os.WriteFile(filepath.Join(cfg, ch.Fir), []byte(tc.data), 0644); err != nil {
			t.Fatal(err)
		}
		err := make_fir("test", dir, &ch, 192000)
		if tc.valid {
			if err != nil {
				t.Fatal(err)
			}
		} else if err == nil || !strings.Contains(err.Error(), "Q15") {
			t.Errorf("FIR %q: %v", tc.data, err)
		}
	}
}

func TestAudioSumBits(t *testing.T) {
	old := audio_modules
	t.Cleanup(func() { audio_modules = old })
	audio_modules = nil
	t.Setenv("JTFRAME", filepath.Join("..", "..", ".."))
	t.Cleanup(macros.Backup())
	macros.MakeFromMap(map[string]string{"JTFRAME_MCLK": "48000000"})
	for _, feedback := range []bool{false, true} {
		cfg := MemConfig{Audio: Audio{
			Rsum: "1k", Rsum_feedback_res: feedback,
			Channels: []AudioCh{
				{Name: "sum", Module: "jt03_psg", Rsum: "1k"},
				{Name: "single", Module: "jt03_psg_split", Rsum: "1k"},
				{Name: "half", Module: "jt03_psg", Rsum: "1k", Pre: "0.5"},
				{Name: "raw", Data_width: 8, Vpp: "0.284", Rsum: "1k"},
			},
			PCB: []AudioPCB{{Rfb: "1k", Rsums: []string{"1k", "1k", "1k", "1k"}}},
		}}
		if err := Make_audio(&cfg, "test", t.TempDir()); err != nil {
			t.Fatal(err)
		}
		for i, want := range []string{"8'h80", "8'h20", "8'h40", "8'h20"} {
			ch := cfg.Audio.Channels[i]
			if ch.Gain != want {
				t.Errorf("feedback=%t %s gain = %s, want %s", feedback, ch.Name, ch.Gain, want)
			}
		}
		if got := cfg.Audio.PCB[0].Gaincfg; got != "48'h80_80_80_80" {
			t.Errorf("unexpected PCB gains %s", got)
		}
	}
}

func TestAudioAccumulatorCalibration(t *testing.T) {
	old := audio_modules
	t.Cleanup(func() { audio_modules = old })
	audio_modules = nil
	t.Setenv("JTFRAME", filepath.Join("..", "..", ".."))
	t.Cleanup(macros.Backup())
	macros.MakeFromMap(map[string]string{"JTFRAME_MCLK": "48000000"})
	for _, tc := range []struct {
		name string
		bits int
		gain string
	}{
		{"vlm5030", 0, "0.323"},
		{"jt03_fm", 0, "0.5"},
		{"jt89", 2, "0.66"},
		{"jt6295", 2, "1"},
		{"jt12", 3, "2.6"},
		{"jtcus30", 3, "2"},
	} {
		cfg := MemConfig{Audio: Audio{Rsum: "1k", Rsum_feedback_res: true, Channels: []AudioCh{
			{Name: "sum", Module: tc.name, Rsum: "1k"},
			{Name: "reference", Data_width: 16, Vpp: tc.gain, Rsum: "1k"},
		}}}
		if err := Make_audio(&cfg, "test", t.TempDir()); err != nil {
			t.Fatal(err)
		}
		mod := audio_modules[tc.name]
		if mod.SumBits != tc.bits || cfg.Audio.Channels[0].gain != cfg.Audio.Channels[1].gain {
			t.Errorf("%s: vpp=%s sum_bits=%d, want effective gain %s with %d bits", tc.name, mod.Vpp, mod.SumBits, tc.gain, tc.bits)
		}
	}
}

func TestInvalidSumBits(t *testing.T) {
	old := audio_modules
	t.Cleanup(func() { audio_modules = old })
	audio_modules = nil
	root := t.TempDir()
	t.Setenv("JTFRAME", root)
	dir := filepath.Join(root, "hdl", "sound")
	if err := os.MkdirAll(dir, 0755); err != nil {
		t.Fatal(err)
	}
	for _, bits := range []int{-1, 8, 9} {
		buf := fmt.Sprintf("bad: {data_width: 8, sum_bits: %d}", bits)
		if err := os.WriteFile(filepath.Join(dir, "audio_mod.yaml"), []byte(buf), 0644); err != nil {
			t.Fatal(err)
		}
		if err := load_audio_modules(); err == nil || !strings.Contains(err.Error(), "sum_bits") || !strings.Contains(err.Error(), "bad") {
			t.Errorf("sum_bits=%d: got %v", bits, err)
		}
	}
}

func Test_normalize_gains(t *testing.T) {
	channels := []float64{
		1.0,
		2.0,
		3.0,
		4.0,
	}
	const global_gain = 1.5
	normalize_gains(channels, global_gain)
	expected := []float64{
		1.0 / 4.0 * global_gain,
		2.0 / 4.0 * global_gain,
		3.0 / 4.0 * global_gain,
		4.0 / 4.0 * global_gain,
	}
	for k, _ := range expected {
		if channels[k] != expected[k] {
			t.Errorf("Expected gain %.2f for channel %d. Got %.2f",
				expected[k], k, channels[k])
		}
	}
}

func must_eng(t *testing.T, s string) float64 {
	t.Helper()
	f, e := eng2float(s)
	if e != nil {
		t.Fatal(e)
	}
	return f
}

// broken audio settings are returned as errors
func Test_audio_errors(t *testing.T) {
	if _, e := eng2float("10x"); e == nil || !strings.Contains(e.Error(), "unknown suffix") {
		t.Errorf("Expected an unknown suffix error, got %v", e)
	}
	if _, e := Gain2dec("8'hZZ"); e == nil {
		t.Error("Expected a Gain2dec error")
	}
	ch := AudioCh{Name: "ch", RC: []AudioRC{{R: "1q", C: "1n"}}}
	if e := make_rc(&ch, 192000); e == nil {
		t.Error("Expected make_rc to reject a bad resistor")
	}
	fir := filepath.Join(t.TempDir(), "bad.csv")
	os.WriteFile(fir, []byte("0.5\nabc\n"), 0644)
	ch = AudioCh{Name: "ch", Fir: "bad.csv"}
	if e := make_fir("nosuchcore", filepath.Dir(fir), &ch, 192000); e == nil {
		t.Error("Expected make_fir to reject a bad coefficient")
	}
	cfg := MemConfig{Clocks: map[string][]ClockCfg{"clk48": {{Freq: "1MHz"}}}}
	if e := make_clocks(&cfg); e == nil || !strings.Contains(e.Error(), "no outputs") {
		t.Errorf("Expected a clock error, got %v", e)
	}
}

func Test_gain2dec(t *testing.T) {
	if g, _ := Gain2dec("8'h80"); g != "1.00" {
		t.Error("Bad conversion")
	}
	if g, _ := Gain2dec("8'h40"); g != "0.50" {
		t.Error("Bad conversion")
	}
	if g, _ := Gain2dec("8'h20"); g != "0.25" {
		t.Error("Bad conversion")
	}
	if g, _ := Gain2dec("8'hC0"); g != "1.50" {
		t.Error("Bad conversion")
	}
	if g, _ := Gain2dec("8'hE0"); g != "1.75" {
		t.Error("Bad conversion")
	}
}

func Test_parallel_res(t *testing.T) {
	if p, _ := parallel_res(1.0, 1.0); fmt.Sprintf("%.2f", p) != "0.50" {
		t.Errorf("Bad value %.2f", p)
	}
	if p, _ := parallel_res(2.0, 1.0); fmt.Sprintf("%.2f", p) != "0.67" {
		t.Errorf("Bad value %.2f", p)
	}
	if p, _ := parallel_res(2.0, 6.0); fmt.Sprintf("%.2f", p) != "1.50" {
		t.Errorf("Bad value %.2f", p)
	}
}

func Test_resistor_div(t *testing.T) {
	if fmt.Sprintf("%.2f", resistor_div(1.0, 1.0)) != "0.50" {
		t.Error("Bad value")
	}
	if fmt.Sprintf("%.2f", resistor_div(2.0, 1.0)) != "0.67" {
		t.Error("Bad value")
	}
	if fmt.Sprintf("%.2f", resistor_div(2.0, 6.0)) != "0.25" {
		t.Error("Bad value")
	}
}

func Test_fill_PCB_configurations(t *testing.T) {
	pcbs := []AudioPCB{
		{Rfb: "10k", Rsums: []string{"5k", "3k"}},
		{Rfb: "24k", Rsums: []string{"15k", "30k", "25k"}},
		{Rfb: "34k", Rsums: []string{"25k", "10k", "35k", "40k"}},
	}
	e := fill_PCB_configurations(pcbs, 0)
	if e != nil {
		t.Error(e)
	}
	expected := []string{
		"48'h80_4C",
		"48'h4C_40_80",
		"48'h20_24_80_33",
	}
	for k, pcb := range pcbs {
		if pcb.Gaincfg != expected[k] {
			t.Errorf("Mismatched gain string")
			t.Log("Got", pcb.Gaincfg)
			t.Log("Expected", expected[k])
		}
	}
}

func Test_fill_PCB_configurations_preamp(t *testing.T) {
	pcbs := []AudioPCB{
		{Rfb: "10k", Rsums: []string{"5k", "3k"}, Pres: []float64{0.5, 0.5}},
		{Rfb: "24k", Rsums: []string{"15k", "30k", "25k"}, Pres: []float64{0.25, 1.5, 1.0}},
		{Rfb: "34k", Rsums: []string{"25k", "10k", "35k", "40k"}, Pres: []float64{3.0}},
	}
	e := fill_PCB_configurations(pcbs, 0)
	if e != nil {
		t.Error(e)
	}
	expected := []string{
		"48'h80_4C",
		"48'h66_80_2A",
		"48'h1A_1E_6A_80",
	}
	for k, pcb := range pcbs {
		if pcb.Gaincfg != expected[k] {
			t.Errorf("Mismatched gain string")
			t.Log("Got", pcb.Gaincfg)
			t.Log("Expected", expected[k])
		}
	}
}

func Test_fill_PCB_configurations_gain(t *testing.T) {
	pcbs := []AudioPCB{
		{Rfb: "10k", Rsums: []string{"5k", "3k"}},
		{Rfb: "10k", Rsums: []string{"5k", "3k"}, Gain: 1.5},
	}
	if e := fill_PCB_configurations(pcbs, 1.2); e != nil {
		t.Fatal(e)
	}
	expected := []string{"48'h99_5C", "48'hE6_8A"}
	for k, pcb := range pcbs {
		if pcb.Gaincfg != expected[k] {
			t.Errorf("PCB %d: got %s, expected %s", k, pcb.Gaincfg, expected[k])
		}
	}
	loud := []AudioPCB{{Rfb: "10k", Rsums: []string{"5k", "3k"}, Gain: 2.0}}
	if e := fill_PCB_configurations(loud, 1.2); e == nil {
		t.Errorf("a gain over 0xFF was accepted: %s", loud[0].Gaincfg)
	}
}

func Test_extract_gains(t *testing.T) {
	pcbcfg := AudioPCB{
		Rfb:   "1k",
		Rsums: []string{"1k", "2k", "3k", "4k", "5k"},
		Pres:  []float64{1.0, 1.5, 1.8, 0.7, 0.3},
	}
	gains, e := pcbcfg.extract_gains()
	if e != nil {
		t.Error(e)
	}
	expected := []float64{1.0, 1.5 / 2, 1.8 / 3, 0.7 / 4, 0.3 / 5}
	for k, _ := range gains {
		if gains[k] != expected[k] {
			t.Errorf("Value mismatch for index %d, got %.2f, wanted %.2f", k, gains[k], expected[k])
		}
	}
}

func Test_pad_PCB_configurations(t *testing.T) {
	if pcbs := pad_PCB_configurations(nil); len(pcbs) != 0 {
		t.Errorf("no PCB table must stay empty, got %d entries", len(pcbs))
	}
	pcbs := pad_PCB_configurations([]AudioPCB{{Gaincfg: "48'h80"}, {Gaincfg: "48'hFE"}})
	if len(pcbs) != 8 {
		t.Fatalf("got %d entries, expected 8", len(pcbs))
	}
	for k, pcb := range pcbs {
		expected := "48'h80"
		if k == 1 {
			expected = "48'hFE"
		}
		if pcb.Gaincfg != expected {
			t.Errorf("PCB %d: got %s, expected %s", k, pcb.Gaincfg, expected)
		}
	}
}

// Loading the package must not need $JTFRAME: audio_mod.yaml is read when
// audio is generated. The test binary is run again without JTFRAME
func TestPackageLoadsWithoutJTFRAME(t *testing.T) {
	cmd := exec.Command(os.Args[0], "-test.run=^$")
	cmd.Env = []string{"PATH=" + os.Getenv("PATH")}
	if out, e := cmd.CombinedOutput(); e != nil {
		t.Errorf("%v\n%s", e, out)
	}
}

func TestMissingAudioModulesIsAnError(t *testing.T) {
	old := audio_modules
	defer func() { audio_modules = old }()
	audio_modules = nil
	t.Setenv("JTFRAME", t.TempDir())
	if e := load_audio_modules(); e == nil {
		t.Error("expected an error for a missing audio_mod.yaml")
	}
}

func TestChannelHighpass(t *testing.T) {
	hp := AudioRC{R: "4.7k", C: "86.6n"}
	lp := AudioRC{R: "10.07k", C: "47n"}
	for _, ch := range []AudioCh{
		{Name: "plain"},
		{Name: "fixed", RC: []AudioRC{lp, lp}},
		{Name: "switch", RC: []AudioRC{lp, lp, lp}, Rc_en: true},
		{Name: "fir", Fir: "example.csv"},
	} {
		base := ch
		if err := make_rc(&base, 192000); err != nil || base.HPole != "" {
			t.Fatalf("bypass %+v: %v", base, err)
		}
		ch.Highpass = &hp
		if err := make_rc(&ch, 192000); err != nil || ch.HPole != "15'h7E5E" || ch.Pole != base.Pole || ch.Filters != base.Filters {
			t.Fatalf("highpass %+v: %v", ch, err)
		}
	}
	for _, bad := range []AudioRC{{}, {R: "1k"}, {R: "0", C: "0"}, {R: "10k", C: "47p"}, {R: "1M", C: "10u"}, {R: "1k", C: "5x"}} {
		ch := AudioCh{Name: "voice", Highpass: &bad}
		if err := make_rc(&ch, 192000); err == nil || !strings.Contains(err.Error(), "voice highpass") {
			t.Errorf("%+v: %v", bad, err)
		}
	}
}
