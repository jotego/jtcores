/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-12-2026 */

package cmd

import (
	"fmt"

	"jotego/jtframe/common"
	"jotego/jtframe/resets"

	"github.com/spf13/cobra"
)

var resets_cmd = &cobra.Command{
	Use:   "resets [core-name...]",
	Short: "Find blocks that get the reset of another clock domain",
	Long:  man_blurb("jtframe-resets", "Find blocks that get the reset of another clock domain."),
	RunE:  run_resets,
}

func init() {
	rootCmd.AddCommand(resets_cmd)
}

func run_resets(cmd *cobra.Command, args []string) error {
	all_cores, e := get_corenames(args)
	if e != nil {
		return e
	}
	cmd.SilenceUsage = true
	for _, corename := range all_cores {
		found, check_e := resets.Check(corename)
		e = common.JoinErrors(e, check_e)
		for _, crossing := range found {
			e = common.JoinErrors(e, fmt.Errorf("%s", crossing))
		}
	}
	return e
}
