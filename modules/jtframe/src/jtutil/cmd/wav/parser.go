/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package wav

import (
	"fmt"
	"strings"

	"github.com/spf13/cobra"
	"jtutil/vcd"
)

type wav_parser_t struct {
	input_fname, signal_name string
	lnfile                   *vcd.LnFile
	signal                   *vcd.VCDSignal
	ss                       vcd.VCDData
	wav_file                 *WavFile
	repeat                   float64
	skip, skip_silence       bool
}

func RunWavCmd(cmd *cobra.Command, args []string) error {
	cmd.SilenceUsage = true
	parser := wav_parser_t{
		lnfile:      &vcd.LnFile{},
		input_fname: "test.vcd",
	}

	if len(args) > 0 {
		parser.input_fname = args[0]
	}

	parser.signal_name, _ = cmd.Flags().GetString("signal")
	parser.skip, _ = cmd.Flags().GetBool("skip")
	return parser.Parse()
}

func (w *wav_parser_t) Parse() error {
	if e := w.lnfile.Open(w.input_fname); e != nil {
		return e
	}
	defer w.lnfile.Close()
	var e error
	if w.ss, e = vcd.GetSignals(w.lnfile); e != nil {
		return e
	}
	for _, each := range w.ss {
		each.Save() // initial values, restored for each signal dumped
	}
	dumped := 0
	for _, w.signal = range w.ss {
		name := w.signal.Name
		if !w.is_match(name) {
			continue
		}
		w.wav_file = MakeWav()
		w.repeat = 0
		w.skip_silence = w.skip
		for _, each := range w.ss {
			each.Restore()
		}
		w.lnfile.Reset()
		w.move_vcd_data_to_wav()
		e := w.wav_file.Dump(name + ".wav")
		if e != nil {
			return e
		}
		dumped++
	}
	if dumped == 0 {
		return fmt.Errorf("No signals dumped")
	}
	return nil
}

func (w *wav_parser_t) is_match(name string) bool {
	dont_filter := w.signal_name == ""
	return dont_filter || strings.Contains(name, w.signal_name)
}

func (w *wav_parser_t) move_vcd_data_to_wav() {
	for {
		w.write_value_to_wav()
		if !w.next() {
			break
		}
	}
}

func (w *wav_parser_t) write_value_to_wav() {
	snd := w.get_16bit_value()
	if w.skip_silence && snd == 0 {
		w.repeat = 0
		return
	}
	w.skip_silence = false
	for w.repeat >= 1.0 {
		w.wav_file.append(snd)
		w.repeat -= 1.0
	}
}

func (w *wav_parser_t) get_16bit_value() int16 {
	if w.signal.MSB == 15 {
		return int16(w.signal.Value)
	}
	if w.signal.MSB < 15 {
		return int16(w.signal.Value << (15 - w.signal.MSB))
	}
	// > 15
	return int16(w.signal.Value >> (w.signal.MSB - 15))

}

func (w *wav_parser_t) next() bool {
	const period_48k_in_ps = 20833333
	tnow := w.lnfile.Time()
	tnext := tnow + period_48k_in_ps
	is_new_data := w.lnfile.MoveTo(w.ss, tnext)
	if !is_new_data {
		return false
	}
	tnext = w.lnfile.Time()
	w.repeat += (float64(tnext) - float64(tnow)) / float64(period_48k_in_ps)
	return true
}
