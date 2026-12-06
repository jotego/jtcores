/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"context"
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/spf13/cobra"
	"jtutil/regression"
)

var regression_opts regression.Options
var regression_accept, regression_unaccept, regression_reject []string
var regression_review string
var regression_busy bool

var regressionCmd = &cobra.Command{
	Use:   "regression",
	Short: "Run the MiSTer hardware regression",
	Long: `Runs every game that has a CAB file on the MiSTer boards and compares the
captured frames with $JOTEGO/regression/<core>/<setname>/ref.

Sources, choose one:
  --commit <hash>  the compile-all zip $JOTEGO/core-builds/<hash>.zip. The games
                   are release/cab/*.cab
  --poll           the newest successful compile-all build, downloaded with gh
                   when its zip is missing. Nothing happens if it was tested
                   already or another regression is running
  --core <cores>   the games of these cores, a comma-separated list, from a
                   fresh release folder: the RBFs in $JTROOT/release/mister,
                   MRA files from jtframe mra and the cores/<core>/ver/*/reg.cab
                   files. A dirty tree is allowed

The release folder goes to /media/fat/_<hash> of each board with jtbin2mr, which
needs MISTERPASSWD and wipes the core settings; a board whose copy takes over
10 minutes is left out. Each board then takes the next game from a shared
queue: load_core, cab_session_start, wait for the status file
/tmp/jtcap/status.json, fetch the PNGs. The load has its own limit;
the capture limit is 1.2*(M+1)/50 seconds for a CAB whose last line is M (50 Hz
is the lowest refresh rate of the cores). An operational error is retried once,
then recorded as ERROR with /tmp/MiSTer.log; the board reboots after each one
and leaves the run if it does not come back. Frame mismatches are not retried.

Results go to $JOTEGO/regression/<core>/<setname>/{new,fail,error} and the
progress to $JOTEGO/regression/log/<hash>.json (manual-<hash>[-dirty].json for
--core, which never marks a commit as tested). Running the same commit again
resumes it; --commit also reruns its ERROR games.

--accept <names> makes the new/ or fail/ frames of each setname, or of all the
pending games of each core, the new ref/. --unaccept <names> turns ref/ back into
new/ for review. --reject <names> moves new/ or fail/ to rejected/, replacing an
older rejected/; the next capture of the game removes it. All three log a manual
line in the game's log and run no capture. --accept, --unaccept, --reject,
--review and --busy cannot be combined, nor used with a source.

--busy tells whether a regression is running: it prints "regression in progress"
and exits with 0, or prints "no regression in progress" and exits with 1. It
needs no board and does not wait for the lock.

--review[=address] serves web pages, at localhost:8090 by default, to look at the
pending frames of each core and accept or reject them, one game or a whole core
at a time, and to look at the references of each core and reject them. Use
--review=:8090 to reach it from other computers.`,
	Args: cobra.NoArgs,
	RunE: run_regression_cmd,
}

func init() {
	flag := regressionCmd.Flags()
	flag.StringVar(&regression_opts.Commit, "commit", "", "Test the compile-all zip of this commit")
	flag.BoolVar(&regression_opts.Poll, "poll", false, "Test the newest successful compile-all build")
	flag.StringSliceVar(&regression_opts.Cores, "core", nil, "Test these cores from the working tree")
	flag.StringSliceVar(&regression_opts.Boards, "boards", []string{"mister.home", "mister2.home", "mister3.home"}, "MiSTer host names")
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
	jotego := os.Getenv("JOTEGO")
	if jotego == "" {
		return fmt.Errorf("JOTEGO must name the private regression data directory")
	}
	if regression_busy {
		return regression_busy_cmd(cmd, filepath.Join(jotego, "regression"))
	}
	cores, e := manual_regression_cores(regression_opts.Cores)
	if e != nil {
		return e
	}
	cmd.SilenceUsage = true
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
	opts.Root, opts.Builds = filepath.Join(jotego, "regression"), filepath.Join(jotego, "core-builds")
	opts.Source, opts.Out = project_root(), cmd.OutOrStdout()
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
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
		if !safe_manual_regression_name(name) {
			return nil, fmt.Errorf("--core must be a list of core names")
		}
		if !seen[name] {
			seen[name] = true
			cores = append(cores, name)
		}
	}
	return cores, nil
}

func safe_manual_regression_name(name string) bool {
	if name == "" {
		return false
	}
	for _, c := range name {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '_' || c == '-') {
			return false
		}
	}
	return true
}

func project_root() string {
	root := os.Getenv("JTROOT")
	if root == "" {
		root, _ = os.Getwd()
	}
	root, _ = filepath.Abs(root)
	return root
}
