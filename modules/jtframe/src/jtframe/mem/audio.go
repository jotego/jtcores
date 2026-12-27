/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package mem

import (
	"bufio"
	"errors"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"text/template"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
)

var audio_modules map[string]AudioModule
var audio_template_functions template.FuncMap

func init() {
	audio_template_functions = template.FuncMap{
		"gain2dec": Gain2dec,
	}
}

func Make_audio(cfg *MemConfig, core, outpath string) error {
	if e := load_audio_modules(); e != nil {
		return e
	}
	fill_audio_clock(&cfg.Audio)
	const fs = float64(192000)
	// assign information derived from the module type
	if e := validate_channels(cfg.Audio.Channels); e != nil {
		return e
	}
	_, _, rtotal, e := find_rlimits(cfg.Audio.Channels)
	if e != nil {
		return e
	}
	if e = fill_global_pole(&cfg.Audio, fs); e != nil {
		return e
	}
	if len(cfg.Audio.PCB) > 8 {
		return fmt.Errorf("audio.pcb supports up to 8 entries")
	}
	global_gain := float64(cfg.Audio.Gain)
	if !(global_gain >= 0 && global_gain < 4) {
		return fmt.Errorf("audio.gain must be positive and below 4")
	}
	cfg.Audio.Boost = global_gain >= 2
	if cfg.Audio.Boost {
		global_gain /= 2
	}
	if e = fill_PCB_configurations(cfg.Audio.PCB, global_gain); e != nil {
		return e
	}
	cfg.Audio.PCB = pad_PCB_configurations(cfg.Audio.PCB)
	if cfg.Audio.PCB_offset < 0 || cfg.Audio.PCB_offset > 63 {
		return fmt.Errorf("audio.pcb_offset must be within 0..63, not %d", cfg.Audio.PCB_offset)
	}

	rsum, e := eng2float(cfg.Audio.Rsum)
	if e != nil {
		return e
	}
	if rsum == 0 {
		rsum = rtotal
	}
	for k, _ := range cfg.Audio.Channels {
		ch := &cfg.Audio.Channels[k]
		mod, fnd := audio_modules[ch.Module]
		if fnd {
			copy_module_data(mod, ch)
		}
		if ch.rout, e = eng2float(ch.Rout); e != nil {
			return e
		}
		if e = make_sallen_key(outpath, ch, fs); e != nil {
			return e
		}
		if e = make_audio_filters(core, outpath, ch, fs); e != nil {
			return e
		}
		ch_res, e := parse_eng(ch.Rsum, ch.rout)
		if e != nil {
			return e
		}
		if cfg.Audio.Rsum_feedback_res {
			ch.gain = rsum / ch_res
		} else {
			rother := rtotal - ch_res
			rgnd := rsum
			if rother != 0 {
				rgnd, e = parallel_res(rsum, rother)
				if e != nil {
					return e
				}
			}
			ch.gain = resistor_div(rgnd, ch_res)
		}
		for _, factor := range []string{ch.Pre, ch.Vpp} {
			if factor == "" {
				continue
			}
			f, e := parse_eng(factor, ch.rout)
			if e != nil {
				return e
			}
			ch.gain *= f
		}
		ch.gain = math.Ldexp(ch.gain, mod.SumBits)
	}
	if e = normalize_channels(cfg.Audio.Channels, global_gain, cfg.verbose); e != nil {
		return e
	}
	const MaxCh = 6
	if len(cfg.Audio.Channels) > MaxCh {
		return fmt.Errorf("ERROR: Audio configuration requires %d channels, but maximum supported is %d", len(cfg.Audio.Channels), MaxCh)
	}
	// fill up to 6 channels
	if len(cfg.Audio.Channels) > 0 {
		for k := len(cfg.Audio.Channels); k < MaxCh; k++ {
			cfg.Audio.Channels = append(cfg.Audio.Channels, AudioCh{Gain: "8'h00"})
		}
	}
	cfg.Audio.Stereo = macros.IsSet("JTFRAME_STEREO")
	return nil
}

var eng_re = regexp.MustCompile(`^[\d]*(\.[\d]+)?`)

// eng2float parses a value with an engineering suffix
func eng2float(s string) (float64, error) {
	return parse_eng(s, 0)
}

// parse_eng also takes the para and rout suffixes, relative to
// the output impedance of the channel module
func parse_eng(s string, rout float64) (float64, error) {
	s = strings.TrimSpace(s)
	input := s
	sm := eng_re.FindString(s)
	mant, _ := strconv.ParseFloat(sm, 64)
	s = s[len(sm):]
	if len(s) == 0 {
		return mant, nil
	}
	if sm == "" && s != "" {
		mant = 1.0
	}
	switch s {
	// output impedance of sound chips
	case "para":
		return mant * rout / (mant + rout), nil // parallel of a resistor with module's output impedance
	case "ay":
		return mant * 4.0, nil // gain for an AY-3-8910 connected to 10 kOhm
	case "rout":
		return mant * rout, nil
	// standard suffixes
	case "p":
		return mant * 1e-12, nil
	case "n":
		return mant * 1e-9, nil
	case "u":
		return mant * 1e-6, nil
	case "m":
		return mant * 1e-3, nil
	case "k":
		return mant * 1e3, nil
	case "M":
		return mant * 1e6, nil
	case "G":
		return mant * 1e9, nil
	case "T":
		return mant * 1e12, nil
	default:
		return 0, fmt.Errorf("ERROR: unknown suffix %s\n in %s (mem.yaml)", s, input)
	}
}

// a coefficient of the low pass filter
// b coefficient = 1-a
// Tangent function used for frequency pre-warping
func calc_a(rc AudioRC, fs float64, bits int, rout float64) (string, int, error) {
	r, e := parse_eng(rc.R, rout)
	if e != nil {
		return "", 0, e
	}
	c, e := parse_eng(rc.C, rout)
	if e != nil {
		return "", 0, e
	}
	if r <= 0 || c <= 0 {
		return "", 0, fmt.Errorf("RC values must be positive (r=%q, c=%q)", rc.R, rc.C)
	}
	fc := math.Round(1.0 / (2 * math.Pi * r * c))
	var a float64
	if fc < fs/4 {
		wc := math.Tan(math.Pi * fc / fs)
		a = math.Round((1.0 - wc) / (wc + 1.0) * (math.Pow(2, float64(bits)) - 1.0))
	}
	if a == 0 {
		return "", int(fc), fmt.Errorf("zero RC coefficient at %.0f Hz (r=%s, c=%s, sample rate %.0f Hz), check units or omit the pole", fc, rc.R, rc.C, fs)
	}
	return fmt.Sprintf("%04X", int(a)&0xffff), int(fc), nil
}

// load_audio_modules reads audio_mod.yaml the first time it is needed, so
// commands that do not generate audio do not depend on $JTFRAME
func load_audio_modules() error {
	if audio_modules != nil {
		return nil
	}
	buf, e := os.ReadFile(common.FrameworkPath("hdl", "sound", "audio_mod.yaml"))
	if e != nil {
		return e
	}
	var modules map[string]AudioModule
	if e := common.UnmarshalYAML(buf, &modules); e != nil {
		return e
	}
	for name, mod := range modules {
		if mod.SumBits < 0 || mod.SumBits >= mod.Data_width {
			return fmt.Errorf("audio module %s: sum_bits must be nonnegative and less than data_width (%d), got %d", name, mod.Data_width, mod.SumBits)
		}
	}
	audio_modules = modules
	return nil
}

// The buffer in a unity-gain Sallen-Key stage gives this denominator:
// 1 + s*C2*(R1+R2) + s*s*R1*R2*C1*C2. R3 replaces R1 with R1||R3
// and attenuates the input by R3/(R1+R3), which is applied through pre.
// The FIR is the truncated impulse response of the bilinear equivalent.
func make_sallen_key(outpath string, ch *AudioCh, fs float64) error {
	sk := ch.SallenKey
	if sk == nil {
		return nil
	}
	if ch.Fir != "" || len(ch.RC) != 0 {
		return fmt.Errorf("audio channel %s: sallen-key cannot be combined with fir or rc", ch.Name)
	}
	if sk.R3 != "" && ch.Pre != "" {
		return fmt.Errorf("audio channel %s: cannot set both pre and sallen-key R3; both affect gain", ch.Name)
	}
	var r [4]float64
	for k, value := range []string{sk.R1, sk.R2, sk.C1, sk.C2} {
		var e error
		if r[k], e = parse_eng(value, ch.rout); e != nil {
			return e
		}
	}
	r1, r2, c1, c2 := r[0], r[1], r[2], r[3]
	if r1 <= 0 || r2 <= 0 || c1 <= 0 || c2 <= 0 {
		return fmt.Errorf("audio channel %s: sallen-key R1, R2, C1 and C2 must be positive", ch.Name)
	}
	if sk.R3 != "" {
		r3, e := parse_eng(sk.R3, ch.rout)
		if e != nil {
			return e
		}
		if r3 <= 0 {
			return fmt.Errorf("audio channel %s: sallen-key R3 must be positive", ch.Name)
		}
		ch.Pre = strconv.FormatFloat(r3/(r1+r3), 'f', -1, 64)
		r1 = r1 * r3 / (r1 + r3)
	}
	a2 := r1 * r2 * c1 * c2
	a1 := c2 * (r1 + r2)
	fc := 1 / (2 * math.Pi * math.Sqrt(a2))
	if fc < 1000 || fc > 24000 {
		fmt.Fprintf(os.Stderr, "WARNING: audio channel %s Sallen-Key cutoff %.0f Hz is outside 1-24 kHz; check component values\n", ch.Name, fc)
	}
	const taps = 68 // jtframe_fir takes up to 127
	coeff := make([]float64, taps)
	k := 2 * fs
	d0 := a2*k*k + a1*k + 1
	b0, b1, b2 := 1/d0, 2/d0, 1/d0
	da1 := (2 - 2*a2*k*k) / d0
	da2 := (a2*k*k - a1*k + 1) / d0
	for n := range coeff {
		x0, x1, x2 := 0.0, 0.0, 0.0
		if n == 0 {
			x0 = 1
		}
		if n == 1 {
			x1 = 1
		}
		if n == 2 {
			x2 = 1
		}
		coeff[n] = b0*x0 + b1*x1 + b2*x2
		if n > 0 {
			coeff[n] -= da1 * coeff[n-1]
		}
		if n > 1 {
			coeff[n] -= da2 * coeff[n-2]
		}
	}
	sum := 0.0
	for _, c := range coeff {
		sum += c
	}
	if math.IsNaN(sum) || math.IsInf(sum, 0) {
		return fmt.Errorf("audio channel %s: invalid Sallen-Key FIR coefficients", ch.Name)
	}
	// Keep the 68-tap DC gain at unity. Spreading the omitted tail across
	// the taps also preserves the response near the natural frequency when
	// a high-Q stage has not fully settled within the FIR window.
	tail := 1 - sum
	weight_sum := float64(taps*(taps+1)) / 2
	for n := range coeff {
		coeff[n] += tail * float64(n+1) / weight_sum
	}
	ch.Fir = "fir_" + ch.Name + ".csv"
	f, e := os.Create(filepath.Join(outpath, ch.Fir))
	if e != nil {
		return e
	}
	for _, c := range coeff {
		_, e = fmt.Fprintf(f, "%.18g\n", c)
		if e != nil {
			f.Close()
			return e
		}
	}
	return f.Close()
}

func make_fir(core, outpath string, ch *AudioCh, fs float64) error {
	const scale = 0x7FFF // 16 bits, signed
	if ch.Fir == "" {
		return nil
	}
	coeff := make([]int, 128)
	folders := []string{
		common.ConfigFilePath(core, ""),
		common.FrameworkPath("hdl", "sound"),
	}
	if ch.SallenKey != nil {
		folders = append([]string{outpath}, folders...)
	}
	fname, e := common.FindFileInFolders(ch.Fir, folders)
	if e != nil {
		return e
	}
	f, e := os.Open(fname)
	if e != nil {
		return e
	}
	defer f.Close()
	scanner := bufio.NewScanner(f)
	cnt := 0
	nonzero := false
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		comment := strings.Index(line, "#")
		if comment == 0 || line == "" {
			continue
		}
		if comment != -1 {
			line = line[0:comment]
		}
		c, e := strconv.ParseFloat(line, 64)
		if e != nil {
			return fmt.Errorf("Cannot parse float number in file %s", ch.Fir)
		}
		if cnt == 127 {
			return fmt.Errorf("Too many coefficients in FIR file %s. jtframe_fir takes up to 127", ch.Fir)
		}
		if math.IsNaN(c) || c < -1 || c >= 1 {
			return fmt.Errorf("FIR coefficient %g in %s does not fit in Q15", c, ch.Fir)
		}
		coeff[cnt] = int(c * scale)
		nonzero = nonzero || coeff[cnt] != 0
		cnt += 1
	}
	if e = scanner.Err(); e != nil {
		return e
	}
	if !nonzero {
		return fmt.Errorf("audio channel %s: FIR %s has no nonzero Q15 coefficients", ch.Name, ch.Fir)
	}
	// Save the file
	fname = ch.Fir
	if i := strings.LastIndex(fname, "."); i != -1 {
		fname = fname[0:i]
	}
	fname += ".hex"
	ch.Firhex = fname
	fname = filepath.Join(outpath, fname)
	var hex strings.Builder
	for _, each := range coeff {
		fmt.Fprintf(&hex, "%04X\n", each&0xffff)
	}
	for range 512 - 128 {
		hex.WriteString("0000\n")
	} // fill the rest of file
	return os.WriteFile(fname, []byte(hex.String()), 0664)
}

func make_rc(ch *AudioCh, fs float64) error {
	const bits = 15
	ch.HPole = ""
	if ch.Highpass != nil {
		a, fc, err := calc_a(*ch.Highpass, fs, bits, ch.rout)
		if err != nil {
			return fmt.Errorf("audio channel %s highpass: %w", ch.Name, err)
		}
		if fc == 0 {
			return fmt.Errorf("audio channel %s highpass: cutoff rounds to zero Hz", ch.Name)
		}
		ch.HPole = fmt.Sprintf("%d'h%s", bits, a)
	}
	if ch.Fir != "" {
		if len(ch.RC) != 0 {
			return fmt.Errorf("audio channel %s: fir cannot be combined with rc", ch.Name)
		}
		ch.Pole = fmt.Sprintf("%d'h00", bits*2)
		ch.Filters = 1 // the FIR one
		return nil
	}
	if !ch.Rc_en && len(ch.RC) > 2 {
		return fmt.Errorf("audio channel %s: more than two poles require rc_en", ch.Name)
	}
	var errs []error
	ch.Filters = 0
	for k := 0; k < len(ch.RC); k += 2 {
		poles := [2]string{"00", "00"}
		for i, rc := range ch.RC[k:min(k+2, len(ch.RC))] {
			if ch.Rc_en && rc.R == "0" && rc.C == "0" {
				ch.Fcut[i] = 0
				continue
			}
			a, fc, err := calc_a(rc, fs, bits, ch.rout)
			if err != nil {
				errs = append(errs, fmt.Errorf("audio channel %s rc[%d]: %w", ch.Name, k+i, err))
				continue
			}
			poles[i], ch.Fcut[i] = a, fc
		}
		hex := fmt.Sprintf("{%d'h%s,%d'h%s}", bits, poles[1], bits, poles[0])
		if ch.Rc_en {
			if k == 0 && len(ch.RC) < 3 {
				ch.Pole = fmt.Sprintf("%s%s_rcen?%s : ", ch.Pole, ch.Name, hex)
			} else {
				ch.Pole = fmt.Sprintf("%s%s_rcen[%d]?%s : ", ch.Pole, ch.Name, k>>1, hex)
			}
		} else {
			ch.Pole = hex
		}
		ch.Filters += 1
	}
	if ch.Rc_en {
		ch.Pole = fmt.Sprintf("%s%d'h0", ch.Pole, bits*2)
	}
	return errors.Join(errs...)
}

func fill_audio_clock(cfg *Audio) {
	fmhz := macros.GetInt("JTFRAME_MCLK")
	if macros.IsSet("JTFRAME_SDRAM96") {
		fmhz /= 2 // clk48 always used for audio
	}
	cfg.FracN, cfg.FracM = find_div(float64(fmhz), 192000.0)
	cfg.FracW = int(math.Ceil(math.Log2(float64(max(cfg.FracM, cfg.FracN))))) + 1
}

func fill_global_pole(cfg *Audio, fs float64) (e error) {
	const bits = 15
	if cfg.RC.R == "" && cfg.RC.C == "" {
		// add a pole at 20kHz for all cores
		cfg.RC.R = "8k"
		cfg.RC.C = "1n"
	}
	cfg.GlobalPole, cfg.GlobalFcut, e = calc_a(cfg.RC, fs, bits, 0)
	if e != nil {
		return fmt.Errorf("audio.rc: %w", e)
	}
	cfg.GlobalPole = fmt.Sprintf("%d'h%s", bits, cfg.GlobalPole)
	return nil
}

func fill_PCB_configurations(pcbs []AudioPCB, global float64) (e error) {
	if global == 0 {
		global = 1.0
	}
	for k, _ := range pcbs {
		if e = pcbs[k].derive_gains(global); e != nil {
			return fmt.Errorf("audio.pcb[%d]: %w", k, e)
		}
	}
	return nil
}

// unused PCB indices take the first configuration, so a header byte
// without a match (0xFF) does not mute the core
func pad_PCB_configurations(pcbs []AudioPCB) []AudioPCB {
	if len(pcbs) == 0 {
		return pcbs
	}
	for len(pcbs) < 8 {
		pcbs = append(pcbs, pcbs[0])
	}
	return pcbs
}

func (pcb *AudioPCB) derive_gains(global float64) error {
	if pcb.Gain != 0 {
		global *= float64(pcb.Gain)
	}
	gains, e := pcb.extract_gains()
	if e != nil {
		return e
	}
	e = normalize_gains(gains, global)
	if e != nil {
		return e
	}
	return pcb.make_gaincfg(gains)
}

func (pcb *AudioPCB) extract_gains() ([]float64, error) {
	if len(pcb.Pres) > len(pcb.Rsums) {
		return nil, fmt.Errorf("more preamp gains than summing resistors")
	}
	gains, e := pcb.calc_opamp_gain()
	if e != nil {
		return nil, e
	}
	pcb.apply_preamp(gains)
	return gains, nil
}

func (pcb *AudioPCB) calc_opamp_gain() ([]float64, error) {
	gains := make([]float64, len(pcb.Rsums))
	rfb, e := eng2float(pcb.Rfb)
	if e != nil {
		return nil, e
	}
	for k, summing_res := range pcb.Rsums {
		rsum, e := eng2float(summing_res)
		if e != nil {
			return nil, e
		}
		if rsum == 0 {
			return nil, fmt.Errorf("zero is not a valid value for rsum")
		}
		gains[k] = rfb / rsum
	}
	return gains, nil
}

func (pcb *AudioPCB) apply_preamp(gains []float64) {
	for k, preamp_gain := range pcb.Pres {
		gains[k] *= preamp_gain
	}
}

func (pcb *AudioPCB) make_gaincfg(all_gains []float64) (e error) {
	asint := make([]int, len(all_gains))
	for k, gain := range all_gains {
		if k > 5 {
			return fmt.Errorf("Too many channels in Audio.PCB")
		}
		if k < len(pcb.Pres) && pcb.Pres[k] == 0 {
			continue
		}
		asint[k], e = float2gain(gain)
		if e != nil {
			return fmt.Errorf("channel %d (rfb=%s): %w", k, pcb.Rfb, e)
		}
	}
	gainstr := ""
	for k, gain := range asint {
		hex := fmt.Sprintf("%02X", gain)
		if k > 0 {
			gainstr = "_" + gainstr
		}
		gainstr = hex + gainstr
	}
	pcb.Gaincfg = "48'h" + gainstr
	return nil
}

func parallel_res(rr ...float64) (req float64, e error) {
	for _, res := range rr {
		if res == 0 {
			return 0, fmt.Errorf("0 is not a valid resistor value")
		}
		req += 1.0 / res
	}
	return 1.0 / req, nil
}

func resistor_div(rgnd, rin float64) float64 {
	rtotal := rgnd + rin
	return rgnd / rtotal
}

func validate_channels(all_channels []AudioCh) error {
	for _, ch := range all_channels {
		if ch.Rsum == "" {
			return fmt.Errorf("rsum missing for audio channel %s\n", ch.Name)
		}
		rsum, e := eng2float(ch.Rsum)
		if e != nil {
			return e
		}
		if rsum <= 0 {
			return fmt.Errorf("rsum must be >0 in audio channel %s\n", ch.Name)
		}
		if ch.Name == "" {
			return fmt.Errorf("ERROR: anonymous audio channels are not allowed in mem.yaml\n")
		}
		_, fnd := audio_modules[ch.Module]
		if !fnd && ch.Module != "" {
			return fmt.Errorf("Error: unknown module statement %s for audio channel %s in mem.yaml\n",
				ch.Module, ch.Name)
		}
	}
	return nil
}

func find_rlimits(all_channels []AudioCh) (rmin, rmax, rtotal float64, e error) {
	for _, ch := range all_channels {
		var rsum float64
		if rsum, e = eng2float(ch.Rsum); e != nil {
			return
		}
		if (rsum > 0 && rsum < rmin) || rmin == 0 {
			rmin = rsum
		}
		if rsum > 0 && rsum > rmax {
			rmax = rsum
		}
		rtotal += rsum
	}
	return rmin, rmax, rtotal, nil
}

func copy_module_data(src AudioModule, dst *AudioCh) {
	dst.Data_width = src.Data_width
	dst.Unsigned = src.Unsigned
	dst.Stereo = src.Stereo
	dst.DCrm = src.DCrm
	dst.Vpp = src.Vpp
	dst.Rout = src.Rout
}

func make_audio_filters(core, outpath string, ch *AudioCh, fs float64) error {
	if e := make_rc(ch, fs); e != nil {
		return e
	}
	return make_fir(core, outpath, ch, fs)
}

func normalize_channels(all_channels []AudioCh, global float64, verbose bool) error {
	if global == 0 {
		global = 1.0
	}
	all_gains := extract_gains(all_channels)
	if err := normalize_gains(all_gains, global); err != nil {
		return err
	}
	for k, _ := range all_gains {
		ch := &all_channels[k]
		ch.gain = all_gains[k]
		intg, e := float2gain(ch.gain)
		if e != nil {
			return fmt.Errorf("audio channel %s: %w", ch.Name, e)
		}
		ch.Gain = fmt.Sprintf("8'h%02X", intg)
		if verbose {
			fmt.Printf("channel %d, gain %X\n", k, ch.Gain)
		}
	}
	return nil
}

func extract_gains(all_channels []AudioCh) (gains []float64) {
	gains = make([]float64, len(all_channels))
	for k, _ := range all_channels {
		gains[k] = all_channels[k].gain
	}
	return gains
}

func normalize_gains(all_gains []float64, global_gain float64) (e error) {
	var gmax float64
	for _, gain := range all_gains {
		if gmax == 0 || gain > gmax {
			gmax = gain
		}
	}
	if len(all_gains) != 0 && gmax <= 0 {
		return fmt.Errorf("cannot normalize audio with no positive gain")
	}
	for k, _ := range all_gains {
		all_gains[k] = all_gains[k] / gmax * global_gain
	}
	return nil
}

func float2gain(gain float64) (int, error) {
	const FRAC_BITS = 7 // must match jtframe_sndchain.WD
	const INTEGER = 1 << FRAC_BITS
	intg := int(gain * INTEGER)
	if intg == 0 {
		return 0, fmt.Errorf("gain %.8g converts to 0x00 (minimum 1/%d)", gain, INTEGER)
	}
	if (intg &^ 0xff) != 0 {
		return 0, fmt.Errorf("Error: cannot fit audio gain in 8 bits\n")
	}
	return intg, nil
}

func Gain2dec(hex string) (string, error) {
	if len(hex) < 4 || len(hex) > 5 {
		return "", fmt.Errorf("Bad format: %s", hex)
	}
	hex = hex[3:]
	integer, e := strconv.ParseInt(hex, 16, 64)
	if e != nil {
		return "", e
	}
	asfloat := float64(integer) / 128.0
	return fmt.Sprintf("%.2f", asfloat), nil
}
