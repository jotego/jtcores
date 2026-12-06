/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"fmt"
	"os"
	// "path/filepath"
	"github.com/spf13/cobra"
)

// inputsCmd represents the inputs command
var inputsCmd = &cobra.Command{
	Use:   "inputs path-to-file",
	Short: "Convert files obtained with JTFRAME_INPUT_RECORD to sim_inputs.hex",
	Long:  man_blurb("jtutil-inputs", "Convert files obtained with JTFRAME_INPUT_RECORD to sim_inputs.hex."),
	RunE:  inputs_run,
	Args:  cobra.MinimumNArgs(1),
}

var inputArgs struct {
	Verbose      *bool
	Offset, Skip *int
}

func init() {
	rootCmd.AddCommand(inputsCmd)

	// Here you will define your flags and configuration settings.

	// Cobra supports Persistent Flags which will work for this command
	// and all subcommands, e.g.:
	// inputsCmd.PersistentFlags().String("foo", "", "A help for foo")

	// Cobra supports local flags which will only run when this command
	// is called directly, e.g.:
	inputArgs.Verbose = inputsCmd.Flags().BoolP("verbose", "v", false, "verbose")
	inputArgs.Offset = inputsCmd.Flags().IntP("offset", "o", 0, "Add a frame offset to the output (may be negative).")
	inputArgs.Skip = inputsCmd.Flags().IntP("skip", "s", 0, "Completely skip the given number of data points")
}

func inputs_run(cmd *cobra.Command, args []string) error {
	data, e := os.ReadFile(args[0])
	if e != nil {
		return e
	}
	if len(data) < 2 {
		return fmt.Errorf("%s has no input data", args[0])
	}
	fout, e := os.Create("sim_inputs.hex")
	if e != nil {
		return e
	}
	defer fout.Close()
	// optional dummy lines at the beginning
	for k := 0; k < *inputArgs.Offset; k++ {
		fmt.Fprintln(fout, "0")
	}
	// data conversion
	d := 0
	d_full := 0
	fcnt := 0
	ftotal := 0
	negoff := max(-1*(*inputArgs.Offset), 0)
	k0 := 0
	if *inputArgs.Skip < (len(data) >> 1) {
		k0 = *inputArgs.Skip << 1
	}
	if int(data[0]) == 0 && int(data[1]) != 0 && k0 == 0 {
		// automatically skip a bad first frame where
		// inputs are not zero for a delta-frame of zero
		k0 = 2
	}
	for k := k0; k+1 < len(data); k += 2 {
		fdiff := int(data[k]) & 0xff
		dxor := int(data[k+1]) & 0xff
		// skip frame if the supplied offset is negative
		if fdiff > negoff {
			fdiff -= negoff
			negoff = 0
		} else {
			negoff -= fdiff
			d = d ^ dxor
			continue
		}
		fcnt += fdiff + 1
		if dxor == 0 {
			continue
		}
		ftotal += fcnt
		for ; fcnt > 0; fcnt-- { // fill with old data
			fmt.Fprintf(fout, "%X\n", d_full)
		}
		// calculate the new data
		d = d ^ dxor
		d_full = (d & 0xfc) << 2
		if (d & 1) != 0 {
			d_full |= 1
		}
		if (d & 2) != 0 {
			d_full |= 4
		}
	}
	fmt.Printf("Input data for %d frames\n", ftotal+*inputArgs.Offset)
	if *inputArgs.Verbose {
		fmt.Println(`Remember to match the DIP switches in simulation.
Look in $ROM/*.dip for the default values. Run jtsim -dipsw hex-value`)
	}
	return fout.Close()
}
