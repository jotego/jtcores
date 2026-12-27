/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */
package cmd

import (
	"fmt"
	"jotego/jtframe/common"
	"path/filepath"
	"syscall"

	"jtutil/regression"

	"github.com/spf13/cobra"
)

var mame_frames_opts regression.MameFrameOptions

var mameFramesCmd = &cobra.Command{
	Use:   "mame-frames",
	Short: "Accept new regression frames that match MAME",
	Long: man_blurb("jtutil-mame-frames", `Compares the new/ frames of each game in $JOTEGO/regression that has no ref/
with the frames that MAME renders for cores/<core>/ver/<setname>/reg.cab. A match
makes new/ the ref/. --dryrun compares without changing anything.`),
	Args: cobra.NoArgs,
	RunE: run_mame_frames_cmd,
}

func init() {
	flag := mameFramesCmd.Flags()
	flag.StringVar(&mame_frames_opts.Core, "core", "", "Only check the games of this core")
	flag.StringSliceVar(&mame_frames_opts.Setnames, "setname", nil, "Only check these setnames")
	flag.BoolVar(&mame_frames_opts.Dryrun, "dryrun", false, "Compare without promoting")
	flag.IntVar(&mame_frames_opts.Jobs, "jobs", 4, "Games compared at the same time")
	flag.StringVar(&mame_frames_opts.MAME, "mame", "mame", "MAME executable")
	flag.StringVar(&mame_frames_opts.ROMPath, "rompath", common.MameROMs(), "MAME ROM folder")
	rootCmd.AddCommand(mameFramesCmd)
}

func run_mame_frames_cmd(cmd *cobra.Command, args []string) error {
	jotego, e := common.Jotego()
	if e != nil {
		return e
	}
	for _, name := range append([]string{mame_frames_opts.Core}, mame_frames_opts.Setnames...) {
		if name != "" && !regression.ValidName(name) {
			return fmt.Errorf("%q is not a core or setname", name)
		}
	}
	cmd.SilenceUsage = true
	syscall.Umask(regression.Umask)
	opts := mame_frames_opts
	if opts.Source, e = project_root(); e != nil {
		return e
	}
	opts.Root, opts.Out = filepath.Join(jotego, "regression"), cmd.OutOrStdout()
	ctx, stop := interrupt_ctx()
	defer stop()
	results, e := regression.RunMameFrames(ctx, opts)
	count := map[string]int{}
	for _, r := range results {
		count[r.Verdict]++
	}
	fmt.Fprintf(cmd.OutOrStdout(), "%d games: %d PASS, %d FAIL, %d BUSY\n", len(results), count["PASS"], count["FAIL"], count["BUSY"])
	return e
}
