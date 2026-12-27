/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"errors"
	"os"

	"github.com/spf13/cobra"
	"jtutil/cmd/wav"
)

var verbose bool

// rootCmd represents the base command when called without any subcommands
var rootCmd = &cobra.Command{
	Use:   "jtutil",
	Short: "JTFRAME utility collection",
	Long: `JTFRAME utility collection.

Use "man jtutil" for the overview. Use "man jtutil-<command>" for
top-level commands and "man jtutil-<command>-<subcommand>" for nested
commands, for example "man jtutil-sdram", "man jtutil-vcd", or
"man jtutil-vcd-frame-diff".`,
}

func Execute() {
	err := rootCmd.Execute()
	if err != nil {
		var coded interface{ ExitCode() int }
		if errors.As(err, &coded) {
			os.Exit(coded.ExitCode())
		}
		os.Exit(1)
	}
}

func init() {
	rootCmd.PersistentFlags().BoolVarP(&verbose, "verbose", "v", false, "Verbose")
	add_wav_cmd()
}

func add_wav_cmd() {
	var wavCmd = &cobra.Command{
		Use:   "wav [test.vcd]",
		Short: "Creates a WAV file from the given VCD dump",
		Long:  man_blurb("jtutil-wav", "Create a WAV file from the given VCD dump."),
		RunE:  wav.RunWavCmd,
		Args:  cobra.MaximumNArgs(1),
	}
	wavCmd.Flags().StringP("signal", "s", "", "All signals with partial matches to this name will be dumped")
	wavCmd.Flags().BoolP("skip", "k", false, "skip initial silence in input file")
	rootCmd.AddCommand(wavCmd)
}

// exit_status ends jtutil with a given exit code. Commands that have already
// reported the problem set cmd.SilenceErrors, so nothing else is printed
type exit_status struct {
	msg  string
	code int
}

func (e exit_status) Error() string { return e.msg }
func (e exit_status) ExitCode() int { return e.code }

// silent_exit returns an exit code without an error message
func silent_exit(cmd *cobra.Command, code int, msg string) error {
	cmd.SilenceErrors = true
	return exit_status{msg, code}
}
