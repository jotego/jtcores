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
	Long: man_blurb("jtutil-seed", `Runs jtcore repeatedly with different --seed values until one build passes or --max-trials is reached.

Options consumed by jtutil seed must appear before core:
    --max-trials n        Stop after n seed builds
    --nosta-trials n      Stop after n seed builds when the core sets JTFRAME_NOSTA (default 2)
    --give-up n           Stop after n seeds fail setup by more than --give-up-ns with
                          hold met (default 3, 0 disables)
    --give-up-ns s        Setup slack below which such a seed counts (default -1.0)
    --parallel n          Run up to n jtcore seed builds at the same time
    --parallel=n          Same as --parallel n
    --help | -h           Show this summary

The remaining arguments are passed to jtcore. Each jtcore run gets a distinct
--seed and --output folder. The Quartus build runs under <output>/build, and
its console output is written to <output>/jtcore.log. Runs invoke jtcore with
--nocopy and -u JTFRAME_NOSTA; as jobs finish, jtutil seed copies the best RBF
seen so far into the normal release/<target>/ folder. The default output base is:
	    $JTROOT/cores/<core-name>/seed/<target>

JTFRAME_NOSTA builds never pass STA, so they would always use every trial. The best
RBF of a few seeds is kept instead, as later seeds rarely improve the slack.

A seed that fails setup by more than 1 ns while hold is met points to a design limit:
later seeds rarely help. Seeds failing setup and hold together are bad placements and
often pass on a later seed, so they do not count towards --give-up.

Create a jtseed.last file in the current folder to stop after the current batch.`),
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
