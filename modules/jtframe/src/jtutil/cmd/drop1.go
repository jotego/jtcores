/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"bufio"
	"io"
	"os"

	"github.com/spf13/cobra"
)

var drop1_args struct {
	low bool
	pad int
}

// drop1Cmd represents the drop1 command
var drop1Cmd = &cobra.Command{
	Use:   "drop1",
	Short: "Drop one byte out of two from stdin and write to stdout",
	Long:  man_blurb("jtutil-drop1", "Drop one byte out of two from stdin and write to stdout."),
	RunE: func(cmd *cobra.Command, args []string) error {
		return drop1(os.Stdin, os.Stdout, drop1_args.low, drop1_args.pad)
	},
}

func init() {
	rootCmd.AddCommand(drop1Cmd)
	drop1Cmd.Flags().BoolVarP(&drop1_args.low, "lower", "l", false, "output the lower byte")
	drop1Cmd.Flags().IntVarP(&drop1_args.pad, "pad", "p", 0, "pad the output file upto the given size")
}

// drop1 keeps a running byte index, so short reads from a pipe do not
// change which byte of each pair is kept
func drop1(in io.Reader, out io.Writer, sel_low bool, pad int) error {
	reader := bufio.NewReader(in)
	writer := bufio.NewWriter(out)
	keep := 1
	if sel_low {
		keep = 0
	}
	count := 0
	for index := 0; ; index++ {
		b, e := reader.ReadByte()
		if e == io.EOF {
			break
		}
		if e != nil {
			return e
		}
		if index&1 != keep {
			continue
		}
		e = writer.WriteByte(b)
		if e != nil {
			return e
		}
		count++
	}
	if diff := pad - count; diff > 0 {
		_, e := writer.Write(make([]byte, diff))
		if e != nil {
			return e
		}
	}
	return writer.Flush()
}
