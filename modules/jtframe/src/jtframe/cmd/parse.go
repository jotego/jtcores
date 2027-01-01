/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-1-2023 */

package cmd

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"text/template"

	"jotego/jtframe/macros"

	"github.com/Masterminds/sprig/v3" // more template functions
	"github.com/spf13/cobra"
)

var target, output_filename string
var parse_defs, parse_undefs []string

// parseCmd represents the parse command
var parseCmd = &cobra.Command{
	Use:   "parse <core-name> <template path>",
	Short: "Parses a text template and replaces core macro definitions in it",
	Long:  man_blurb("jtframe-parse", "Parse a text template and replace JTFRAME macro definitions."),
	Args:  cobra.ExactArgs(2),
	Run: func(cmd *cobra.Command, args []string) {
		Must(validate_target("parse", target))
		parsed, e := parse_txt(args[0], args[1], parse_defs)
		Must(e)
		Must(write_parsed(parsed))
	},
}

func init() {
	rootCmd.AddCommand(parseCmd)
	flag := parseCmd.Flags()

	flag.StringVarP(&target, "target", "t", "mist", "Target platform, one of the folders in $JTFRAME/target")
	flag.StringSliceVarP(&parse_undefs, "undef", "u", nil, "Undefines macros, separated by commas")
	flag.StringSliceVarP(&parse_defs, "def", "d", nil, "Defines macros, separated by comma")
	flag.StringVarP(&output_filename, "output", "o", "/dev/stdout", "Output file")
}

// the standard output is written directly, as opening /dev/stdout would
// truncate a redirected file
func write_parsed(parsed []byte) error {
	if output_filename == "/dev/stdout" {
		_, e := os.Stdout.Write(parsed)
		return e
	}
	return os.WriteFile(output_filename, parsed, 0664)
}

var funcMap = template.FuncMap{
	"env": os.Getenv,
}

func parse_txt(corename, tpath string, newdef []string) ([]byte, error) {
	if e := macros.MakeMacrosWithout(corename, target, parse_undefs, newdef...); e != nil {
		return nil, e
	}

	basename := filepath.Base(tpath)
	t, e := template.New(basename).Funcs(sprig.FuncMap()).Funcs(funcMap).ParseFiles(tpath)
	if e != nil {
		fmt.Println(e)
		os.Exit(1)
	}
	var buffer bytes.Buffer
	template_info := struct {
		Macros map[string]string
	}{
		Macros: macros.CopyToMap(),
	}
	e = t.Execute(&buffer, template_info)
	if e != nil {
		return nil, e
	}
	return buffer.Bytes(), nil
}
