/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"bufio"
	"bytes"
	"context"
	"encoding/binary"
	"fmt"
	"hash/crc32"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
)

// Main writes the core's audio as audio.pcm (16-bit stereo at 192 kHz) and
// audio.idx ("<frame> <first sample>" lines and "end <samples> <period>").
// The result folders keep audio.crc, one CRC32 per frame for comparison, and
// audio.flac, a 48 kHz copy to listen to. The raw files are removed.
const (
	audio_rate      = 192000
	audio_out_rate  = 48000
	audio_crc_name  = "audio.crc"
	audio_flac_name = "audio.flac"
	start_window    = audio_rate / 10 // samples after reset checked for a start-up pop
	start_pop_dbfs  = -40.0           // a start-up peak above it is a pop
)

type audio_frame struct {
	frame   uint64
	samples int
	crc     uint32
}

// reduce_audio replaces audio.pcm and audio.idx in dir by audio.crc and
// audio.flac for frames 1..last. A folder without audio.idx is left as it is.
// Cores whose sample strobe never pulses record no samples: that is no audio.
// note tells when the compared frames from..last are too silent: the whole
// game is then rejected
func reduce_audio(ctx context.Context, dir string, from, last uint64) (note string, e error) {
	idx_path, pcm_path := filepath.Join(dir, "audio.idx"), filepath.Join(dir, "audio.pcm")
	if _, e := os.Stat(idx_path); os.IsNotExist(e) {
		return "", nil
	}
	peak_path := filepath.Join(dir, "audio.peak")
	count, e := read_peak_count(peak_path)
	if e != nil {
		return "", e
	}
	discard := func() error {
		if count != nil {
			if e := os.Remove(peak_path); e != nil {
				return e
			}
		}
		if e := os.Remove(pcm_path); e != nil {
			return e
		}
		return os.Remove(idx_path)
	}
	starts, total, e := read_audio_idx(idx_path)
	if e != nil {
		return "", e
	}
	if count != nil && uint64(*count) > total {
		return "", fmt.Errorf("audio.peak exceeds the recording length")
	}
	if total == 0 {
		return "", discard()
	}
	pcm, e := os.ReadFile(pcm_path)
	if e != nil {
		return "", e
	}
	if uint64(len(pcm)) != 4*total {
		return "", fmt.Errorf("audio.pcm has %d bytes, audio.idx gives %d samples", len(pcm), total)
	}
	frames := make([]audio_frame, 0, last)
	for f := uint64(1); f <= last; f++ {
		start, ok := starts[f]
		if !ok {
			return "", fmt.Errorf("audio.idx lacks frame %d", f)
		}
		end, ok := starts[f+1]
		if !ok {
			return "", fmt.Errorf("audio.idx lacks frame %d", f+1)
		}
		if end < start {
			return "", fmt.Errorf("audio.idx: frame %d ends before it starts", f)
		}
		frames = append(frames, audio_frame{f, int(end - start), crc32.ChecksumIEEE(pcm[4*start : 4*end])})
	}
	from = max(min(from, last), 1)
	l := measure_loudness(pcm[4*starts[from]:4*starts[last+1]], audio_rate)
	if l.audible_ratio() < audio_min_audible {
		note = fmt.Sprintf("audio too silent, %.0f%% audible", 100*l.audible_ratio())
	}
	var crc bytes.Buffer
	if l.audible > 0 {
		fmt.Fprintf(&crc, "# frames %d-%d: %.1f LUFS, %.0f%% audible, peak %.1f dBFS\n", from, last, l.lufs, 100*l.audible_ratio(), l.peak)
	} else {
		fmt.Fprintf(&crc, "# frames %d-%d: no audible block, 0%% audible\n", from, last)
	}
	fmt.Fprintf(&crc, "# start-up peak %d in the first 100 ms\n", start_peak(pcm[4*starts[1]:4*starts[last+1]]))
	if count != nil {
		samples := starts[last+1] - starts[1]
		if uint64(*count) > samples {
			return "", fmt.Errorf("audio.peak exceeds the replay length")
		}
		fmt.Fprintf(&crc, "# snd_peak %d of %d replay samples\n", *count, samples)
	}
	fmt.Fprintf(&crc, "# frame samples crc32 of 16-bit stereo samples at %d Hz\n", audio_rate)
	for _, f := range frames {
		fmt.Fprintf(&crc, "%d %d %08x\n", f.frame, f.samples, f.crc)
	}
	e = os.WriteFile(filepath.Join(dir, audio_crc_name), crc.Bytes(), 0640)
	if e != nil {
		return "", e
	}
	e = write_flac(ctx, pcm[4*starts[1]:4*starts[last+1]], filepath.Join(dir, audio_flac_name))
	if e != nil {
		return "", e
	}
	return note, discard()
}

func read_peak_count(path string) (*uint32, error) {
	data, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	n, err := strconv.ParseUint(strings.TrimSpace(string(data)), 10, 32)
	if err != nil {
		return nil, fmt.Errorf("audio.peak: %w", err)
	}
	count := uint32(n)
	return &count, nil
}

func audio_snd_peak(path string) *uint32 {
	f, err := os.Open(path)
	if err != nil {
		return nil
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() && strings.HasPrefix(sc.Text(), "#") {
		var count uint32
		if _, err := fmt.Sscanf(sc.Text(), "# snd_peak %d", &count); err == nil {
			return &count
		}
	}
	return nil
}

func read_audio_idx(path string) (map[uint64]uint64, uint64, error) {
	f, e := os.Open(path)
	if e != nil {
		return nil, 0, e
	}
	defer f.Close()
	starts := make(map[uint64]uint64)
	var prev_frame, prev_start uint64
	first := true
	sc := bufio.NewScanner(f)
	for n := 1; sc.Scan(); n++ {
		w := strings.Fields(sc.Text())
		if len(w) != 2 && !(len(w) == 3 && w[0] == "end") {
			return nil, 0, fmt.Errorf("audio.idx line %d: %q", n, sc.Text())
		}
		if w[0] == "end" {
			total, e := strconv.ParseUint(w[1], 10, 64)
			if e != nil || total < prev_start {
				return nil, 0, fmt.Errorf("audio.idx line %d: bad sample count", n)
			}
			if sc.Scan() {
				return nil, 0, fmt.Errorf("audio.idx: data after the end line")
			}
			if e = sc.Err(); e != nil {
				return nil, 0, e
			}
			return starts, total, nil
		}
		frame, e1 := strconv.ParseUint(w[0], 10, 64)
		start, e2 := strconv.ParseUint(w[1], 10, 64)
		if e1 != nil || e2 != nil || !first && (frame <= prev_frame || start < prev_start) {
			return nil, 0, fmt.Errorf("audio.idx line %d: %q", n, sc.Text())
		}
		starts[frame] = start
		prev_frame, prev_start, first = frame, start, false
	}
	if e = sc.Err(); e != nil {
		return nil, 0, e
	}
	return nil, 0, fmt.Errorf("audio.idx has no end line")
}

// write_flac resamples to 48 kHz. bitexact leaves the encoder version out of the file
func write_flac(ctx context.Context, pcm []byte, path string) error {
	cmd := exec.CommandContext(ctx, "ffmpeg", "-nostdin", "-loglevel", "error", "-y",
		"-f", "s16le", "-ar", strconv.Itoa(audio_rate), "-ac", "2", "-i", "pipe:0",
		"-ar", strconv.Itoa(audio_out_rate), "-c:a", "flac", "-map_metadata", "-1",
		"-fflags", "+bitexact", "-flags:a", "+bitexact", path)
	cmd.Stdin = bytes.NewReader(pcm)
	if out, e := cmd.CombinedOutput(); e != nil {
		return fmt.Errorf("ffmpeg: %w\n%s", e, out)
	}
	return nil
}

// audio_header reads the loudness line of audio.crc. lufs is NaN without
// audible blocks; ok is false for files without the line
func audio_header(path string) (lufs, audible, peak float64, ok bool) {
	data, e := os.ReadFile(path)
	if e != nil {
		return
	}
	line, _, _ := strings.Cut(string(data), "\n")
	_, rest, found := strings.Cut(line, ": ")
	if !found || !strings.HasPrefix(line, "# frames ") {
		return
	}
	parts := strings.Split(rest, ", ")
	if len(parts) < 2 {
		return
	}
	lufs, peak = math.NaN(), math.NaN()
	if _, e = fmt.Sscanf(parts[0], "%f LUFS", &lufs); e != nil {
		lufs = math.NaN()
	}
	if _, e = fmt.Sscanf(parts[1], "%f%% audible", &audible); e != nil {
		return
	}
	if len(parts) > 2 {
		fmt.Sscanf(parts[2], "peak %f dBFS", &peak)
	}
	return lufs, audible / 100, peak, true
}

// start_peak is the largest sample magnitude of the first start_window samples.
// Games are silent right after reset, so sound there is a pop, often a step in
// the DC level of the sound output
func start_peak(pcm []byte) int {
	n, top := min(len(pcm)/4, start_window), 0
	for i := 0; i < 2*n; i++ {
		x := int(int16(binary.LittleEndian.Uint16(pcm[2*i:])))
		top = max(top, x, -x)
	}
	return top
}

// audio_start_pop reads the start-up peak line of audio.crc in dBFS. ok is
// false for files without the line or with a peak below start_pop_dbfs
func audio_start_pop(path string) (dbfs float64, ok bool) {
	data, e := os.ReadFile(path)
	if e != nil {
		return 0, false
	}
	for line := range strings.SplitSeq(string(data), "\n") {
		if !strings.HasPrefix(line, "#") {
			break
		}
		var peak int
		if _, e := fmt.Sscanf(line, "# start-up peak %d", &peak); e == nil && peak > 0 {
			dbfs = 20 * math.Log10(float64(peak)/32768)
			return dbfs, dbfs > start_pop_dbfs
		}
	}
	return 0, false
}

// silence_note tells when the audio.crc loudness line marks a silent capture
func silence_note(path string) string {
	_, audible, _, ok := audio_header(path)
	if !ok || audible >= audio_min_audible {
		return ""
	}
	return fmt.Sprintf("audio too silent, %.0f%% audible", 100*audible)
}

func read_audio_crc(path string) (map[uint64]audio_frame, error) {
	data, e := os.ReadFile(path)
	if e != nil {
		return nil, e
	}
	frames := make(map[uint64]audio_frame)
	for n, line := range strings.Split(string(data), "\n") {
		if line == "" || line[0] == '#' {
			continue
		}
		var f audio_frame
		if _, e = fmt.Sscanf(line, "%d %d %x", &f.frame, &f.samples, &f.crc); e != nil {
			return nil, fmt.Errorf("%s line %d: %w", path, n+1, e)
		}
		frames[f.frame] = f
	}
	return frames, nil
}

// compare_audio counts the frames from..last of got that differ from ref in length or CRC
func compare_audio(ref, got string, from, last uint64) (differ, total int, e error) {
	r, e := read_audio_crc(ref)
	if e != nil {
		return 0, 0, e
	}
	g, e := read_audio_crc(got)
	if e != nil {
		return 0, 0, e
	}
	for f := from; f <= last; f++ {
		gf, ok := g[f]
		if !ok {
			return 0, 0, fmt.Errorf("%s lacks frame %d", got, f)
		}
		total++
		if rf, ok := r[f]; !ok || rf != gf {
			differ++
		}
	}
	return differ, total, nil
}

// audio_verdict describes an audio mismatch, empty when it matches or neither
// folder has audio. is_new marks a capture whose reference has no audio yet
func audio_verdict(ref, got string, from, last uint64) (msg string, is_new bool, e error) {
	_, ref_e := os.Stat(ref)
	_, got_e := os.Stat(got)
	switch {
	case ref_e != nil && got_e != nil:
		return "", false, nil
	case ref_e != nil:
		return "audio has no reference", true, nil
	case got_e != nil:
		return "no audio, ref has audio", false, nil
	}
	differ, total, e := compare_audio(ref, got, from, last)
	if e != nil {
		return "", false, e
	}
	if differ == 0 {
		return "", false, nil
	}
	return fmt.Sprintf("audio %d/%d frames differ", differ, total), false, nil
}

// adopt_audio adds the audio of a capture whose frames match ref/ to a ref/
// that has none yet, and logs it as an AUDIO row
func (r *runner) adopt_audio(game, dir string) error {
	ref := filepath.Join(game, "ref")
	for _, name := range []string{audio_flac_name, audio_crc_name} { // the CRC file last: it marks ref/ as having audio
		src, dst := filepath.Join(dir, name), filepath.Join(ref, name)
		if e := copy_file(src, dst+".tmp"); e != nil {
			return e
		}
		if e := os.Rename(dst+".tmp", dst); e != nil {
			return e
		}
	}
	crc, e := reference_crc(ref)
	if e != nil {
		return e
	}
	return game_log(game, strings.TrimPrefix(r.key, "manual-"), "AUDIO", crc)
}
