/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-1-2023 */

package cmd

import (
	"errors"
	"fmt"
	"jotego/jtframe/common"
	"os"
	"strings"

	"path/filepath"

	"github.com/spf13/cobra"
)

var verbose bool

var rootCmd = &cobra.Command{
	Use:   "jtframe",
	Short: "JTFRAME project utilities",
	Long: `JTFRAME project utilities.

Use "man jtframe" for the overview. Use "man jtframe-<command>" for
command-specific documentation, for example "man jtframe-mem" or
"man jtframe-mra".`,
	PersistentPreRun: func(cmd *cobra.Command, args []string) {
		Must(common.CheckEnv())
	},
}

// Execute adds all child commands to the root command and sets flags appropriately.
// This is called by main.main(). It only needs to happen once to the rootCmd.
func Execute() {
	err := rootCmd.Execute()
	if err != nil {
		os.Exit(1)
	}
}

// Must ends the program when e is not nil. Only cmd ends the program
func Must(e error) {
	if e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}

func init() {
	rootCmd.PersistentFlags().BoolVarP(&verbose, "verbose", "v", false, "verbose")
	// Cobra also supports local flags, which will only run
	// when this action is called directly.
	// rootCmd.Flags().BoolP("toggle", "t", false, "Help message for toggle")
}

var cannot_solve_corename error = errors.New("Cannot derive the core name from the current path")

func get_corenames(args []string) ([]string, error) {
	if len(args) > 0 {
		for _, corename := range args {
			if e := valid_core(corename); e != nil {
				return nil, e
			}
		}
		return args, nil
	}
	corename, e := get_corename(args)
	if e != nil {
		return nil, e
	}
	return []string{corename}, nil
}

// Check that the core folder exist
func valid_core(name string) error {
	if e := valid_folder_name(name, "core"); e != nil {
		return e
	}
	fi, e := os.Stat(common.CorePath(name))
	if e != nil || !fi.IsDir() {
		return fmt.Errorf("%s is not a valid core name", name)
	}
	return nil
}

// valid_folder_name checks that name is a plain folder name
func valid_folder_name(name, kind string) error {
	dirname, rest := filepath.Split(name)
	if dirname != "" {
		return fmt.Errorf("the %s name cannot include paths", kind)
	}
	if rest != name {
		return fmt.Errorf("the %s name must be a valid file name", kind)
	}
	if name == "" {
		return fmt.Errorf("the %s name cannot be blank", kind)
	}
	if name == "." || name == ".." {
		return fmt.Errorf("'%s' is not a valid %s name", name, kind)
	}
	return nil
}

func get_corename(args []string) (string, error) {
	if len(args) > 0 {
		corename := args[0]
		if e := valid_core(corename); e != nil {
			return "", e
		}
		return corename, nil
	}
	// look for the core name in the path
	cwd, _ := os.Getwd()
	cores_path := common.CoresDir()
	rel, e := filepath.Rel(cores_path, cwd)
	if e != nil {
		return "", cannot_solve_corename
	}
	parts := strings.Split(filepath.ToSlash(rel), "/")
	if len(parts) == 0 {
		return "", cannot_solve_corename
	}
	corename := parts[0]
	if e := valid_core(corename); e != nil {
		return "", fmt.Errorf("cannot derive core name from folder %s", cwd)
	}
	return corename, nil
}
