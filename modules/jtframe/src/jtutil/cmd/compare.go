/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"fmt"
	"math"
	"strconv"
	"strings"

	"github.com/spf13/cobra"
	"jtutil/vcd"
)

var cmpArgs vcd.CmpArgs
var t0, t0b string

// compareCmd represents the compare command
var compareCmd = &cobra.Command{
	Use:   "compare file1[.vcd] file2[.vcd] [signal-name]",
	Short: "Compare two VCD databases",
	Long:  man_blurb("jtutil-vcd-compare", "Compare two VCD databases."),
	RunE:  run_compare,
	Args:  cobra.MinimumNArgs(2),
}

func run_compare(cmd *cobra.Command, args []string) error {
	var e error
	if cmpArgs.Time0a, e = convert2ps(t0); e != nil {
		return e
	}
	if cmpArgs.Time0b, e = convert2ps(t0b); e != nil {
		return e
	}
	if cmpArgs.Time0a > 0 && cmpArgs.Time0b == 0 {
		cmpArgs.Time0b = cmpArgs.Time0a
	}
	cmpArgs.Verbose = verbose
	cmd.SilenceUsage = true
	if len(args) == 3 {
		n, e := vcd.Compare(args[0:2], args[2], cmpArgs)
		if e != nil {
			return e
		}
		if n > 0 {
			return fmt.Errorf("%d mismatches in %s", n, args[2])
		}
		return nil
	}
	return vcd.CompareAll(args[0:2], cmpArgs)
}

func convert2ps(s string) (uint64, error) {
	i := 0
	f := 1.0
	sb := s
	for k, each := range []string{"m", "u", "n", "p"} {
		i = strings.Index(s, each)
		if i != -1 {
			f = math.Pow10((k + 1) * -3)
			sb = sb[0:i]
			break
		}
	}
	c, e := strconv.ParseFloat(sb, 64)
	if e != nil {
		return 0, fmt.Errorf("Cannot convert %s to picoseconds", sb)
	}
	return uint64(c * f * 1e12), nil
}

func init() {
	vcdCmd.AddCommand(compareCmd)
	compareCmd.Flags().BoolVarP(&cmpArgs.Ignore_rst, "rst", "r", false, "ignore while any signal called rst is high")
	compareCmd.Flags().IntVarP(&cmpArgs.Mismatch_n, "mismatch", "m", 1, "stop at the given mismatch occurence")
	compareCmd.Flags().StringVarP(&t0, "time", "t", "0", "time at which comparison starts (scientific suffixes accepted)")
	compareCmd.Flags().StringVarP(&t0b, "time_b", "b", "0", "time at which comparison starts for the B (right) VCD. Same as --time if --time_b is ommitted")
}
