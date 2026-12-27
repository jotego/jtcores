/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"context"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"sync"
	"time"
)

// audio_level is the loudness of a result folder, read from the first line of
// audio.crc. Folders from before that line are measured from audio.flac
type audio_level struct {
	SndPeak             *uint32
	LUFS, Peak, Audible float64 // LUFS is NaN for silence
}

type review_level struct {
	Name                             string
	Loudness, Peak, Audible, SndPeak string
	Clipped                          bool
	Changed                          bool // the loudness moved by more than level_changed
}

const level_changed = 0.5

var level_cache sync.Map // audio.flac path and mtime -> audio_level

func slot_level(dir string) (audio_level, bool) {
	if lufs, audible, peak, ok := audio_header(filepath.Join(dir, audio_crc_name)); ok && (math.IsNaN(lufs) || !math.IsNaN(peak)) {
		return audio_level{LUFS: lufs, Peak: peak, Audible: audible, SndPeak: audio_snd_peak(filepath.Join(dir, audio_crc_name))}, true
	}
	flac := filepath.Join(dir, audio_flac_name)
	st, e := os.Stat(flac)
	if e != nil {
		return audio_level{}, false
	}
	key := flac + "@" + strconv.FormatInt(st.ModTime().UnixNano(), 10)
	if l, ok := level_cache.Load(key); ok {
		return l.(audio_level), true
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	pcm, e := exec.CommandContext(ctx, "ffmpeg", "-nostdin", "-loglevel", "error", "-i", flac,
		"-f", "s16le", "-ac", "2", "-ar", strconv.Itoa(audio_out_rate), "-").Output()
	if e != nil {
		return audio_level{}, false
	}
	m := measure_loudness(pcm, audio_out_rate)
	l := audio_level{LUFS: m.lufs, Peak: m.peak, Audible: m.audible_ratio()}
	level_cache.Store(key, l)
	return l, true
}

func (l audio_level) row(name string) review_level {
	r := review_level{Name: name, Loudness: "silent", Peak: "-", Audible: fmt.Sprintf("%.0f%%", 100*l.Audible)}
	r.SndPeak = "–"
	if l.SndPeak != nil {
		r.SndPeak = fmt.Sprint(*l.SndPeak)
		r.Clipped = *l.SndPeak > 0
	}
	if !math.IsNaN(l.LUFS) {
		r.Loudness = fmt.Sprintf("%.1f LUFS", l.LUFS)
	}
	if !math.IsNaN(l.Peak) && !math.IsInf(l.Peak, -1) {
		r.Peak = fmt.Sprintf("%.1f dBFS", l.Peak)
	}
	return r
}

// review_levels gives the rows of the level table: the reference when it has
// audio, the capture and, for both, the change
func review_levels(game, slot string) []review_level {
	got, ok := slot_level(filepath.Join(game, slot))
	if !ok {
		return nil
	}
	ref, has_ref := audio_level{}, false
	if slot == "fail" {
		ref, has_ref = slot_level(filepath.Join(game, "ref"))
	}
	if !has_ref {
		if slot == "ref" {
			return []review_level{got.row("ref")}
		}
		return []review_level{got.row("capture")}
	}
	change := review_level{Name: "change", Loudness: "-", Peak: "-", Audible: "-"}
	if d := got.LUFS - ref.LUFS; !math.IsNaN(d) {
		change.Loudness = fmt.Sprintf("%+.1f dB", d)
		change.Changed = math.Abs(d) > level_changed
	}
	if d := got.Peak - ref.Peak; !math.IsNaN(d) && !math.IsInf(d, 0) {
		change.Peak = fmt.Sprintf("%+.1f dB", d)
	}
	return []review_level{ref.row("ref"), got.row("capture"), change}
}
