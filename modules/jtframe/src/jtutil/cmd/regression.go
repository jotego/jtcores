/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"fmt"
	"jotego/jtframe/common"
	"path/filepath"
	"syscall"
	"time"

	"jtutil/regression"

	"github.com/spf13/cobra"
)

var regression_opts regression.Options
var regression_accept, regression_unaccept, regression_reject []string
var regression_review string
var regression_busy bool

var regressionCmd = &cobra.Command{
	Use:   "regression",
	Short: "Run the MiSTer hardware regression",
	Long: man_blurb("jtutil-regression", `Runs every game that has a CAB file on the MiSTer boards and compares the
captured frames with $JOTEGO/regression/<core>/<setname>/ref. Choose one source:
--commit, --poll or --core. --accept, --unaccept, --reject, --review and --busy
manage the results instead and run no capture. The boards come from --boards or
from $JOTEGO/regression.yaml.`),
	Args: cobra.NoArgs,
	RunE: run_regression_cmd,
}

func init() {
	flag := regressionCmd.Flags()
	flag.StringVar(&regression_opts.Commit, "commit", "", "Test the compile-all zip of this commit")
	flag.BoolVar(&regression_opts.Poll, "poll", false, "Test the newest successful compile-all build")
	flag.StringSliceVar(&regression_opts.Cores, "core", nil, "Test these cores from the working tree")
	flag.StringSliceVar(&regression_opts.Boards, "boards", nil, "MiSTer host names (default: boards in $JOTEGO/regression.yaml)")
	flag.DurationVar(&regression_opts.LoadLimit, "load-limit", 30*time.Second, "Time limit to load a game")
	flag.StringVar(&regression_opts.PublishTo, "publish-to", "github", "Report destination for full runs: github, gitea (GITEA_SERVER_URL, GITEA_REPOSITORY, GITEA_TOKEN) or none")
	flag.StringSliceVar(&regression_accept, "accept", nil, "Make the new or fail frames of these setnames or cores the reference")
	flag.StringSliceVar(&regression_unaccept, "unaccept", nil, "Turn the reference of these setnames or cores back into new frames")
	flag.StringSliceVar(&regression_reject, "reject", nil, "Move the new or fail frames of these setnames or cores to rejected")
	flag.BoolVarP(&regression_busy, "busy", "b", false, "Tell whether a regression is running; exit status 1 when none is")
	flag.StringVar(&regression_review, "review", "", "Serve the review web pages at this address")
	flag.Lookup("review").NoOptDefVal = "localhost:8090"
	// each mode does one thing and ignores the options of a run
	modes := []string{"accept", "unaccept", "reject", "review", "busy"}
	regressionCmd.MarkFlagsMutuallyExclusive(modes...)
	for _, mode := range modes {
		for _, run_flag := range []string{"commit", "poll", "core"} {
			regressionCmd.MarkFlagsMutuallyExclusive(mode, run_flag)
		}
	}
	rootCmd.AddCommand(regressionCmd)
}

func run_regression_cmd(cmd *cobra.Command, args []string) error {
	jotego, e := common.Jotego()
	if e != nil {
		return e
	}
	if regression_busy {
		return regression_busy_cmd(cmd, filepath.Join(jotego, "regression"))
	}
	cores, e := manual_regression_cores(regression_opts.Cores)
	if e != nil {
		return e
	}
	cmd.SilenceUsage = true
	syscall.Umask(regression.Umask)
	if len(regression_accept) > 0 {
		return regression.Accept(filepath.Join(jotego, "regression"), regression_accept, cmd.OutOrStdout())
	}
	if len(regression_unaccept) > 0 {
		return regression.Unaccept(filepath.Join(jotego, "regression"), regression_unaccept, cmd.OutOrStdout())
	}
	if len(regression_reject) > 0 {
		return regression.Reject(filepath.Join(jotego, "regression"), regression_reject, cmd.OutOrStdout())
	}
	if regression_review != "" {
		return regression.Review(filepath.Join(jotego, "regression"), regression_review, cmd.OutOrStdout())
	}
	opts := regression_opts
	opts.Cores = cores
	if opts.Site, e = regression.LoadSite(filepath.Join(jotego, "regression.yaml")); e != nil {
		return e
	}
	if len(opts.Boards) == 0 {
		opts.Boards = opts.Site.Boards
	}
	opts.Root, opts.Builds = filepath.Join(jotego, "regression"), filepath.Join(jotego, "core-builds")
	if opts.Source, e = project_root(); e != nil {
		return e
	}
	opts.Out = cmd.OutOrStdout()
	ctx, stop := interrupt_ctx()
	defer stop()
	return regression.Run(ctx, opts)
}

type regression_idle struct{}

func (regression_idle) Error() string { return "no regression in progress" }
func (regression_idle) ExitCode() int { return 1 }

func regression_busy_cmd(cmd *cobra.Command, root string) error {
	busy, e := regression.Busy(root)
	if e != nil {
		return e
	}
	cmd.SilenceUsage = true
	if busy {
		fmt.Fprintln(cmd.OutOrStdout(), "regression in progress")
		return nil
	}
	fmt.Fprintln(cmd.OutOrStdout(), "no regression in progress")
	cmd.SilenceErrors = true
	return regression_idle{}
}

// manual_regression_cores checks the --core names and drops repeated ones
func manual_regression_cores(names []string) ([]string, error) {
	var cores []string
	seen := map[string]bool{}
	for _, name := range names {
		if !regression.ValidName(name) {
			return nil, fmt.Errorf("--core must be a list of core names")
		}
		if !seen[name] {
			seen[name] = true
			cores = append(cores, name)
		}
	}
	return cores, nil
}

func project_root() (string, error) {
	root, e := common.Root()
	if e != nil {
		return "", e
	}
	return filepath.Abs(root)
}
