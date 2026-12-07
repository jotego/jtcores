/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"fmt"
	"os"

	"github.com/spf13/cobra"
)

// mirrorCmd represents the mirror command
var mirrorCmd = &cobra.Command{
	Use:   "mirror",
	Short: "Find mirrored data in a ROM file",
	Long:  man_blurb("jtutil-mirror", "Find mirrored data in a ROM file."),
	RunE: func(cmd *cobra.Command, args []string) error {
		cmd.SilenceUsage = true
		return mirror(args[0])
	},
	Args: cobra.ExactArgs(1),
}

func init() {
	rootCmd.AddCommand(mirrorCmd)
}

func mirror(fname string) error {
	buf, e := os.ReadFile(fname)
	if e != nil {
		return e
	}
	maxbit := 1
	abits := 0
	last := len(buf) - 1
	for maxbit = 1; maxbit < 0x80000 && (last&maxbit) != 0; maxbit <<= 1 {
		abits++
	}
	// Read the file muting different address bits and find if all are needed
	bits := make([]int, abits)
	somegood := false
	for k := 0; k < abits; k++ {
		bad := false
		for j, _ := range buf {
			if buf[j] != buf[j&^(1<<k)] {
				bad = true
				// fmt.Printf("Failed (%d) at %X <-> %X\n", k, j, j&^(1<<k) )
				break
			}
		}
		if !bad {
			bits[k] = 1
			somegood = true
		}
	}
	fmt.Printf("%s -> %d bits\n", fname, abits)
	if somegood {
		fmt.Println("Some bits are repeated:", bits)
	} else {
		fmt.Println("No redundancy found")
	}
	return nil
}
