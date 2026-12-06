/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"fmt"
	"os"
	"path"
	"strings"

	"github.com/spf13/cobra"
)

// bin2tomlCmd represents the bin2toml command
var bin2tomlCmd = &cobra.Command{
	Use:   "bin2toml <files to convert>",
	Short: "Convert binary files to data statements, usable in mame2mra.toml files",
	Long:  man_blurb("jtutil-bin2toml", "Convert binary files into TOML data statements."),
	Args:  cobra.MinimumNArgs(1),
	RunE: func(cmd *cobra.Command, args []string) error {
		cmd.SilenceUsage = true
		for _, each := range args {
			if e := bin2toml(each); e != nil {
				return e
			}
		}
		return nil
	},
}

func init() {
	rootCmd.AddCommand(bin2tomlCmd)
}

func bin2toml(fname string) error {
	data, e := os.ReadFile(fname)
	if e != nil {
		return e
	}
	var b strings.Builder
	for k, each := range data {
		if k != 0 {
			if (k & 15) == 0 {
				b.WriteString("\n\t")
			} else {
				b.WriteString(" ")
			}
		}
		b.WriteString(fmt.Sprintf("%02X", each))
	}
	setname := path.Base(fname)
	if k := strings.Index(setname, "."); k != -1 {
		setname = setname[0:k]
	}
	setname = strings.ReplaceAll(setname, "_", "")
	fmt.Printf("\t{ setname=\"%s\", data=\"\"\"\\\n\t%s\"\"\"},\n", setname, b.String())
	return nil
}
