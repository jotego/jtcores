/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-9-2022 */

package cmd

import (
	"fmt"
	"os"

	"jotego/jtframe/cfgstr"
	"jotego/jtframe/common"

	"github.com/spf13/cobra"
	"github.com/spf13/pflag"
)

func init() {
	var cfgstrCmd = &cobra.Command{
		Use:   "cfgstr [core-name]",
		Short: `Parses the macros.def file in the cfg folder`,
		Long:  man_blurb("jtframe-cfgstr", "Parse macros.def data and cfgstr templates for a core."),
		Run:   cfgstr_cmd,
		Args:  cobra.MaximumNArgs(1),
	}

	rootCmd.AddCommand(cfgstrCmd)
	flag := cfgstrCmd.Flags()

	flag.StringP("target", "t", "mist", "Target platform, one of the folders in $JTFRAME/target")
	flag.String("tpl", "", "Path to template file")
	flag.Bool("nodbg", false, "Release mode: defines JTFRAME_RELEASE, without debug features")
	flag.StringSliceP("def", "d", nil, "Defines macros, separated by comma")
	flag.StringSliceP("undef", "u", nil, "Undefines macros, separated by comma")
	flag.StringP("output", "o", "cfgstr",
		"Type of output: \n\tcfgstr -> config string\n\tbash -> bash script\n\tcpp -> C preprocessor defines\n\tquartus -> quartus tcl\n\tsimulator name as specified in jtsim")
}

func cfgstr_cmd(cmd *cobra.Command, args []string) {
	cfgstr, e := new_cfgstr_runner(cmd.Flags(), args)
	Must(e)
	e = cfgstr.Run()
	Must(e)
}

func new_cfgstr_runner(flags *pflag.FlagSet, args []string) (cfg *cfgstr.Config, e error) {
	cfg = &cfgstr.Config{}
	cfg.Core, e = get_corename(args)
	if e != nil {
		return nil, e
	}
	target, _ := flags.GetString("target")
	if e = validate_target("cfgstr", target); e != nil {
		return nil, e
	}
	cfg.Target = target
	cfg.Template, _ = flags.GetString("tpl")
	cfg.Add, _ = flags.GetStringSlice("def")
	cfg.Discard, _ = flags.GetStringSlice("undef")
	cfg.Output, _ = flags.GetString("output")
	cfg.Verbose = verbose
	if nodbg, _ := flags.GetBool("nodbg"); nodbg {
		cfg.SetReleaseMode()
	}
	return cfg, nil
}

// validate_target checks that the target is a folder in $JTFRAME/target
func validate_target(command, target string) (e error) {
	folderpath := common.FrameworkPath("target", target)
	folderInfo, e := os.Stat(folderpath)
	if e != nil || !folderInfo.IsDir() || target == "" {
		return fmt.Errorf("jtframe %s: unsupported target '%s'", command, target)
	}
	return nil
}
