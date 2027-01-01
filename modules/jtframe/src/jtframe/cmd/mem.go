/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-8-2022 */

package cmd

import (
	"fmt"

	"jotego/jtframe/common"
	"jotego/jtframe/mem"

	"github.com/spf13/cobra"
)

var mem_args mem.Args

func init() {
	memCmd := &cobra.Command{
		Use:   "mem <core-name>",
		Short: "Parses the core's YAML file to generate RTL files",
		Long:  man_blurb("jtframe-mem", "Generate RTL files from the core mem.yaml definition."),
		Run:   run_mem_cmd,
		Args:  cobra.MaximumNArgs(1),
	}
	rootCmd.AddCommand(memCmd)
	flag := memCmd.Flags()

	flag.StringVarP(&mem_args.Target, "target", "t", "mist", "Target platform, one of the folders in $JTFRAME/target")
	flag.BoolVarP(&mem_args.Local, "local", "l", false, "dumps to local folder. Otherwise uses target folder")
	flag.StringSliceVarP(&mem_args.Add, "def", "d", nil, "Defines macros, separated by commas")
	flag.StringSliceVarP(&mem_args.Discard, "undef", "u", nil, "Undefines macros, separated by commas")
	flag.BoolVar(&mem_args.Nodbg, "nodbg", false, "Release mode: defines JTFRAME_RELEASE, without debug features")
}

func run_mem_cmd(cmd *cobra.Command, args []string) {
	var e error
	mem_args.Core, e = get_corename(args)
	Must(e)
	Must(validate_target("mem", mem_args.Target))
	mem_args.Verbose = verbose
	mem_file := common.ConfigFilePath(mem_args.Core, "mem.yaml")
	if !common.FileExists(mem_file) {
		if verbose {
			fmt.Printf("mem.yaml does not exist for %s\n", mem_args.Core)
		}
		return
	}
	Must(mem.Run(mem_args))
}
