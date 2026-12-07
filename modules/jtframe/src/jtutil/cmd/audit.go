/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"

	"jotego/jtframe/common"
	"jotego/jtframe/mem"

	"github.com/spf13/cobra"
)

// auditCmd represents the audit command
var auditCmd = &cobra.Command{
	Use:   "audit",
	Short: "Creates a CSV file with the audio channel gains used on each core",
	Long:  man_blurb("jtutil-audit", "Create a CSV file with the audio channel gains used on each core."),
	RunE: func(cmd *cobra.Command, args []string) error {
		cmd.SilenceUsage = true
		return audit_audio()
	},
}

func init() {
	rootCmd.AddCommand(auditCmd)
}

func audit_audio() error {
	tmp_dir, e := common.MkdirTemp("jtutil-audit-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(tmp_dir)
	output, e := os.Create("audit.csv")
	if e != nil {
		return e
	}
	defer output.Close()
	var bad []error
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
		if e = report(cfg.Audio.Channels, output); e != nil {
			bad = append(bad, fmt.Errorf("%s: %w", core, e))
		}
	}
	if e = output.Close(); e != nil {
		return e
	}
	return errors.Join(bad...)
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

// report writes the gains of one core. A gain that cannot be converted is
// written as ? and returned as an error once the whole CSV is written
func report(channels []mem.AudioCh, output io.Writer) error {
	var bad []error
	for _, ch := range channels {
		if ch.Name == "" {
			break
		}
		gain, e := mem.Gain2dec(ch.Gain)
		if e != nil {
			bad = append(bad, fmt.Errorf("channel %s: %w", ch.Name, e))
			gain = "?"
		}
		fmt.Fprintf(output, ",%s,%s", ch.Name, gain)
	}
	if len(channels) != 0 {
		fmt.Fprintln(output)
	}
	return errors.Join(bad...)
}
