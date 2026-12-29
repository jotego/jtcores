/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package regression

import (
	"fmt"
	"math"
	"sort"
	"strings"
)

// Games should play at target_lufs. The capture is taken after the per-game
// volume of the MRA (game_vol, 0x80 is unity), so its loudness is the level
// heard and the gain of game_vol is removed before suggesting a new one. A game more than
// lufs_tolerance away gets a suggested game_vol. game_vol cannot go below
// 0x10 (jtframe mra resets lower values to unity) nor above 0xFF, and the
// suggestion never lifts the sample peak above 0 dBFS. When that is not
// enough, the core gain in mem.yaml must change.
const (
	target_lufs    = -23.0
	lufs_tolerance = 2.0
	min_game_vol   = 0x10
	max_game_vol   = 0xFF
	unity_game_vol = 0x80
)

type game_audio struct {
	LUFS    float64 `json:"lufs"`
	Peak    float64 `json:"peak_dbfs"`
	GameVol int     `json:"game_vol"`
}

type volume_advice struct {
	core, set    string
	audio        game_audio
	reach        float64 // level after the suggestion
	suggest      int
	peak_limited bool
}

func vol_db(vol int) float64 { return 20 * math.Log10(float64(vol)/unity_game_vol) }

func advise_volume(games []GameResult) []volume_advice {
	var list []volume_advice
	for _, g := range games {
		if g.Audio == nil || !g.Exception.allows(g.SndPeak) {
			continue
		}
		a := *g.Audio
		vol := a.GameVol
		if vol == 0 {
			vol = unity_game_vol
		}
		if math.Abs(a.LUFS-target_lufs) <= lufs_tolerance {
			continue
		}
		unity := a.LUFS - vol_db(vol)
		want := unity_game_vol * math.Pow(10, (target_lufs-unity)/20)
		peak_max := unity_game_vol * math.Pow(10, (vol_db(vol)-a.Peak)/20)
		v := math.Round(want)
		if peak_max < want {
			v = math.Floor(peak_max)
		}
		suggest := int(math.Max(min_game_vol, math.Min(max_game_vol, v)))
		a.GameVol = vol
		list = append(list, volume_advice{core: g.Core, set: g.Setname, audio: a,
			reach: unity + vol_db(suggest), suggest: suggest, peak_limited: peak_max < want && peak_max < max_game_vol})
	}
	sort.Slice(list, func(i, k int) bool {
		if list[i].core != list[k].core {
			return list[i].core < list[k].core
		}
		return list[i].set < list[k].set
	})
	return list
}

// format_volume_advice adds the audio level section, nothing when every game
// is close to the target
func format_volume_advice(b *strings.Builder, list []volume_advice) {
	if len(list) == 0 {
		return
	}
	fmt.Fprintf(b, "\n## Audio levels\n\n%d games play more than %.0f LU away from the %.0f LUFS target. ", len(list), lufs_tolerance, target_lufs)
	fmt.Fprintln(b, "Loudness and peak are measured with the current `game_vol`.")
	fmt.Fprintln(b)
	fmt.Fprintln(b, "| Game | Loudness | Peak | game_vol | Suggested | New level |")
	fmt.Fprintln(b, "|---|---:|---:|---:|---:|---|")
	for _, a := range list {
		fmt.Fprintf(b, "| `%s/%s` | %.1f | %.1f | 0x%02X | 0x%02X | %s |\n", a.core, a.set, a.audio.LUFS, a.audio.Peak,
			a.audio.GameVol, a.suggest, a.result())
	}
	fmt.Fprintln(b)
	fmt.Fprintln(b, "Merge these entries into the `[Audio] volume` list of each core's `cfg/mame2mra.toml`:")
	core := ""
	for _, a := range list {
		if a.core != core {
			if core != "" {
				fmt.Fprintln(b, "```")
			}
			core = a.core
			fmt.Fprintf(b, "\n`cores/%s/cfg/mame2mra.toml`\n```toml\n", core)
		}
		fmt.Fprintf(b, "{ setname=\"%s\", value=0x%02X },\n", a.set, a.suggest)
	}
	fmt.Fprintln(b, "```")
}

// format_start_pops lists the games with sound right after reset. They do not
// fail, but the pop should be fixed in the core
func format_start_pops(b *strings.Builder, games []GameResult) {
	var list []GameResult
	for _, g := range games {
		if g.StartPop != nil {
			list = append(list, g)
		}
	}
	if len(list) == 0 {
		return
	}
	sort.Slice(list, func(i, k int) bool {
		if list[i].Core != list[k].Core {
			return list[i].Core < list[k].Core
		}
		return list[i].Setname < list[k].Setname
	})
	fmt.Fprintf(b, "\n## Start-up pops\n\n%d games make a sound in the first 100 ms after reset, peaking above %.0f dBFS. ", len(list), start_pop_dbfs)
	fmt.Fprintln(b, "It is often a step in the DC level of the sound output. These games do not fail because of it.")
	fmt.Fprintln(b)
	fmt.Fprintln(b, "| Game | Peak dBFS |")
	fmt.Fprintln(b, "|---|---:|")
	for _, g := range list {
		fmt.Fprintf(b, "| `%s/%s` | %.1f |\n", g.Core, g.Setname, *g.StartPop)
	}
}

func format_mixer_peaks(b *strings.Builder, games []GameResult) {
	var checked int
	var clipped, accepted []string
	for _, g := range games {
		if g.SndPeak == nil {
			continue
		}
		checked++
		if !g.Exception.allows(g.SndPeak) {
			clipped = append(clipped, fmt.Sprintf("| `%s/%s` | %d |", g.Core, g.Setname, *g.SndPeak))
		} else if *g.SndPeak != 0 {
			accepted = append(accepted, fmt.Sprintf("| `%s/%s` | %d | %d | %s |", g.Core, g.Setname, *g.SndPeak, g.Exception.SndPeak, g.Exception.Reason))
		}
	}
	if checked == 0 {
		return
	}
	fmt.Fprintf(b, "\n## Mixer saturation\n\n%d of %d measured games asserted `snd_peak` during replay.\n", len(clipped)+len(accepted), checked)
	format_accepted_peaks(b, accepted)
	if len(clipped) == 0 {
		return
	}
	sort.Strings(clipped)
	fmt.Fprintln(b, "\nCheck the channel gains and final volume before adjusting loudness. Volume advice excludes these games.")
	fmt.Fprintln(b, "\n| Game | Samples with snd_peak |\n|---|---:|")
	for _, row := range clipped {
		fmt.Fprintln(b, row)
	}
}

func format_accepted_peaks(b *strings.Builder, accepted []string) {
	if len(accepted) == 0 {
		return
	}
	sort.Strings(accepted)
	fmt.Fprintf(b, "\nAccepted in `cfg/%s`:\n\n| Game | Samples with snd_peak | Limit | Reason |\n|---|---:|---:|---|\n", core_exceptions_name)
	for _, row := range accepted {
		fmt.Fprintln(b, row)
	}
}

func (a volume_advice) result() string {
	gap := target_lufs - a.reach
	switch {
	case math.Abs(gap) <= lufs_tolerance:
		return fmt.Sprintf("%.1f", a.reach)
	case gap > 0 && a.peak_limited:
		return fmt.Sprintf("%.1f, peaks limit the gain", a.reach)
	case gap > 0:
		return fmt.Sprintf("%.1f, raise the core gain %.1f dB", a.reach, gap)
	default:
		return fmt.Sprintf("%.1f, lower the core gain %.1f dB", a.reach, -gap)
	}
}
