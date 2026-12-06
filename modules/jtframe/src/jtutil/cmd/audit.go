/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"fmt"
	"io"
	"os"
	"path/filepath"

	"github.com/spf13/cobra"
	"jotego/jtframe/mem"
)

// auditCmd represents the audit command
var auditCmd = &cobra.Command{
	Use:   "audit",
	Short: "Creates a CSV file with the audio channel gains used on each core",
	Long:  man_blurb("jtutil-audit", "Create a CSV file with the audio channel gains used on each core."),
	Run: func(cmd *cobra.Command, args []string) {
		e := audit_audio()
		if e != nil {
			fmt.Println(e)
			os.Exit(1)
		}
	},
}

func init() {
	rootCmd.AddCommand(auditCmd)
}

func audit_audio() error {
	tmp_dir, e := os.MkdirTemp("", "jtutil-audit-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(tmp_dir)
	output, e := os.Create("audit.csv")
	if e != nil {
		return e
	}
	defer output.Close()
	for _, core := range get_valid_cores() {
		var cfg mem.MemConfig
		e = mem.ParseFile(core, "mem.yaml", &cfg)
		if e != nil {
			return fmt.Errorf("%w\nwhile parsing %s", e, core)
		}
		e = mem.Make_audio(&cfg, core, tmp_dir)
		if e != nil {
			return fmt.Errorf("%w\nwhile parsing %s", e, core)
		}
		fmt.Fprintf(output, "%s", core)
		report(cfg.Audio.Channels, output)
	}
	return output.Close()
}

// get_valid_cores lists the folders in $CORES with a cfg/mem.yaml file
func get_valid_cores() (valid []string) {
	corepath := os.Getenv("CORES")
	entries, e := os.ReadDir(corepath)
	if e != nil {
		return nil
	}
	valid = make([]string, 0, len(entries))
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		_, e = os.Stat(filepath.Join(corepath, entry.Name(), "cfg", "mem.yaml"))
		if e == nil {
			valid = append(valid, entry.Name())
		}
	}
	return valid
}

func report(channels []mem.AudioCh, output io.Writer) {
	for _, ch := range channels {
		if ch.Name == "" {
			break
		}
		fmt.Fprintf(output, ",%s,%s", ch.Name, mem.Gain2dec(ch.Gain))
	}
	if len(channels) != 0 {
		fmt.Fprintln(output)
	}
}
