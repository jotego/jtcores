/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-6-2026 */

package cmd

import (
	"jtutil/seed"

	"github.com/spf13/cobra"
)

var seed_parallel, seed_max_trials, seed_nosta_trials, seed_give_up int
var seed_give_up_ns float64
var seed_stop, seed_zero bool

var seedCmd = &cobra.Command{
	Use:   "seed [flags] <core> [jtcore options]",
	Short: "Run jtcore repeatedly with different seeds",
	Long: man_blurb("jtutil-seed", `Runs jtcore repeatedly with different --seed values until a build passes STA
or --max-trials is reached. The flags of jtutil seed go before <core>; the
arguments after <core> are passed to jtcore. Use --stop=false to run every
trial and --zero=false to start with a random seed.`),
	RunE: run_seed,
	Args: cobra.ArbitraryArgs,
}

func init() {
	seedCmd.Flags().IntVar(&seed_max_trials, "max-trials", 4, "Stop after n seed builds")
	seedCmd.Flags().IntVar(&seed_nosta_trials, "nosta-trials", 2, "Stop after n seed builds for JTFRAME_NOSTA cores")
	seedCmd.Flags().IntVar(&seed_give_up, "give-up", 3, "Stop after n seeds fail setup by more than --give-up-ns with hold met (0 disables)")
	seedCmd.Flags().Float64Var(&seed_give_up_ns, "give-up-ns", -1.0, "Setup slack below which a seed counts towards --give-up")
	seedCmd.Flags().IntVar(&seed_parallel, "parallel", 1, "Run up to n jtcore seed builds at the same time")
	seedCmd.Flags().BoolVar(&seed_stop, "stop", true, "Stop when a build is STA clean")
	seedCmd.Flags().BoolVar(&seed_zero, "zero", true, "Start with seed zero")
	seedCmd.Flags().SetInterspersed(false)
	rootCmd.AddCommand(seedCmd)
}

func run_seed(cmd *cobra.Command, args []string) error {
	cmd.SilenceUsage = true
	return seed.Run(cmd.Flags(), args)
}
