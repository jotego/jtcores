/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-1-2023 */

package cmd

import (
	"fmt"
	"jotego/jtframe/common"
	"jotego/jtframe/update"
	"os"
	"strings"

	"github.com/spf13/cobra"
)

var up_cfg update.Config
var up_targets []string
var up_all bool

var updateCmd = &cobra.Command{
	Use:   "update [--cores] core1,core2,... <--target mist|mister...>",
	Short: "Lists the update jobs for cores",
	Long:  man_blurb("jtframe-update", "Print the jobs that jtupdate runs to build cores, MRA files and schematics."),
	Run: func(cmd *cobra.Command, args []string) {
		cores, extra := args, []string(nil)
		if dash := cmd.ArgsLenAtDash(); dash >= 0 { // arguments after -- go to jtcore
			cores, extra = args[:dash], args[dash:]
		}
		if len(cores) > 0 && up_cfg.CoreList != "" {
			fmt.Fprintln(os.Stderr, "Error: you cannot specify cores using --cores and arguments at the same time")
			os.Exit(1)
		}
		if len(cores) > 0 {
			up_cfg.CoreList = strings.Join(cores, ",")
		}
		up_cfg.Targets = make(map[string]bool)
		for _, each := range up_targets {
			up_cfg.Targets[each] = true
		}
		if up_all {
			targets, e := common.Targets()
			Must(e)
			for _, each := range targets {
				up_cfg.Targets[each] = true
			}
		}
		Must(update.Run(&up_cfg, extra))
	},
	Args: cobra.ArbitraryArgs,
}

func init() {
	rootCmd.AddCommand(updateCmd)
	flag := updateCmd.Flags()

	flag.StringSliceVarP(&up_targets, "target", "t", []string{"mist", "sidi", "sidi128", "mister", "pocket"}, "Comma separated list of targets")

	// Ignored flags, which are handled on the script side
	flag.Bool("dry", false, "Shows the jobs without running them")
	flag.String("jobs", "", "Limits the number of parallel jobs")
	flag.Bool("network", false, "Use network resources")
	flag.Bool("keep", false, "Do not delete the release folder")
	// Actual flags
	flag.BoolVar(&up_cfg.Nohdmi, "nohdmi", false, "HDMI disabled in MiSTer")
	flag.BoolVar(&up_cfg.Nosnd, "nosnd", false, "define the NOSOUND macro")
	flag.BoolVar(&up_cfg.Nodbg, "nodbg", false, "Release mode: defines JTFRAME_RELEASE, without debug features")
	flag.BoolVar(&up_cfg.Git, "git", false, "Sets $JTBIN as the output and defines JTFRAME_RELEASE")
	flag.BoolVar(&up_cfg.Seed, "seed", false, "Random seed iteration used for compilation")
	flag.BoolVar(&up_cfg.Private, "private", false, "Build for JTALPHA team (defines JTFRAME_RELEASE and a red OSD)")
	flag.BoolVarP(&up_cfg.Skip, "skipRBF", "s", false, "Skip RBF generation and update only MRA files")
	flag.BoolVarP(&up_cfg.SkipROM, "skipROM", "n", false, "Skip ROM generation when parsing MRA files")
	flag.BoolVarP(&up_cfg.MainOnly, "mainonly", "o", false, "Only parse the main version of each game")
	flag.StringVar(&up_cfg.Stamp, "corestamp", "", "Date string for RBF file. Passed to jtcore")
	flag.StringVarP(&up_cfg.CoreList, "cores", "c", "", "Comma separated list of cores")
	flag.StringVarP(&up_cfg.Defs, "def", "d", "", "Comma separated list of macros")
	flag.StringVar(&up_cfg.Group, "group", "", "Core group specified in $JTROOT/.jtupdate")
	flag.BoolVar(&up_all, "all", false, "updates all target platforms")
}
