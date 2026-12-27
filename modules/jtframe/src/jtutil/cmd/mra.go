/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package cmd

import (
	"fmt"
	"jotego/jtframe/mra"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/spf13/cobra"
)

var mra_args struct {
	zip, core, main_only *bool
}

// mraCmd represents the mra command
var mraCmd = &cobra.Command{
	Use:   "mra",
	Short: "MRA inspection utilities",
	Long:  man_blurb("jtutil-mra", "Inspect MRA data and related ZIP usage."),
	RunE:  runMRA,
}

func init() {
	rootCmd.AddCommand(mraCmd)

	mra_args.zip = mraCmd.Flags().BoolP("zip", "z", false, "Shows all zip files used in MRA files")
	mra_args.core = mraCmd.Flags().BoolP("core", "c", false, "Shows games supported by each core")
	mra_args.main_only = mraCmd.Flags().BoolP("main-only", "m", false, "Parse only the main games")
}

func runMRA(cmd *cobra.Command, args []string) error {
	cmd.SilenceUsage = true
	if *mra_args.core && *mra_args.zip {
		return list_cores(true)
	}
	if *mra_args.zip {
		return list_zip()
	}
	if *mra_args.core {
		return list_cores(false)
	}
	return cmd.Help()
}

func list_zip() error {
	zipuse := make(map[string]bool)

	get_mradata := func(fname string, fi os.DirEntry, err error) error {
		game := readin_mra(fname, fi, err)
		if len(game.Rom) == 0 {
			return nil
		}
		names := strings.Split(game.Rom[0].Zip, "|")
		if len(names) == 0 {
			return nil
		}
		if len(names) > 1 && verbose {
			fmt.Println(names)
		}
		last := len(names) - 1
		merged := names[last]
		if merged == "qsound.zip" && len(names) == 2 {
			setname := names[last-1]
			zipuse[setname] = true
		}
		zipuse[merged] = true
		return nil
	}
	e := filepath.WalkDir(filepath.Join(os.Getenv("JTBIN"), "mra"), get_mradata)
	if e != nil {
		return e
	}
	first := true
	for each, _ := range zipuse {
		if !first {
			fmt.Print(" ")
		}
		fmt.Print(each)
		first = false
	}
	return nil
}

// readin_mra returns the MRA data, or a blank MRA for other files
func readin_mra(fname string, fi os.DirEntry, err error) *MRA {
	if !strings.HasSuffix(fname, ".mra") {
		return &MRA{}
	}
	if err != nil {
		fmt.Println(err)
		return &MRA{}
	}
	if fi.IsDir() {
		return &MRA{}
	}
	game, _ := mra.ReadMRA(fname) // keeps what could be read
	if game.Name == "" {
		fmt.Printf("Warning: no game Name for file %s\n", fname)
	}
	return game
}

type game_info struct {
	name, mame_set, zip string
}

type jtcores map[string][]game_info

func cmp_games(a, b game_info) int {
	return strings.Compare(a.name, b.name)
}

func list_cores(include_zip bool) error {
	const delim = "|"
	games, e := get_coregames(delim)
	if e != nil {
		return e
	}
	sorted_cores := sort_cores(games)
	sort_games(games)
	report_games(sorted_cores, games, include_zip)
	return nil
}

func get_coregames(delim string) (jtcores, error) {
	games := make(jtcores)
	get_mradata := func(fname string, fi os.DirEntry, err error) error {
		if is_alternative(fname) && *mra_args.main_only {
			return nil
		}
		game := readin_mra(fname, fi, err)
		if game.Setname == "" {
			return nil
		}
		list, found := games[game.Rbf]
		if !found || list == nil {
			list = make([]game_info, 0, 16)
		}
		info := game_info{
			name:     game.Name,
			mame_set: game.Setname,
		}
		if len(game.Rom) > 0 {
			info.zip = strings.ReplaceAll(game.Rom[0].Zip, "|", " ")
		}
		games[game.Rbf] = append(list, info)
		return nil
	}
	e := filepath.WalkDir(filepath.Join(os.Getenv("JTBIN"), "mra"), get_mradata)
	if e != nil {
		return nil, e
	}
	return games, nil
}

func is_alternative(fname string) bool {
	up2levels := filepath.Dir(filepath.Dir(fname))
	dirname := filepath.Base(up2levels)
	return dirname == "_alternatives"
}

func sort_cores(all_cores jtcores) []string {
	sorted_names := make([]string, 0, len(all_cores))
	for name, _ := range all_cores {
		sorted_names = append(sorted_names, name)
	}
	slices.Sort(sorted_names)
	return sorted_names
}

func sort_games(all_games jtcores) {
	for _, core_games := range all_games {
		slices.SortFunc(core_games, cmp_games)
	}
}

func report_games(cores []string, games jtcores, include_zip bool) {
	game_count := 0
	core_len, game_len, set_len, zip_len := find_longest_names(games)
	format := make_format_string(core_len, game_len, set_len, zip_len, include_zip)
	print_header(format, include_zip)
	for _, corename := range cores {
		core_games := games[corename]
		for _, info := range core_games {
			if include_zip {
				fmt.Printf(format, core_label(corename), info.name, info.mame_set, info.zip)
			} else {
				fmt.Printf(format, core_label(corename), info.name, info.mame_set)
			}
			game_count++
		}
	}
	fmt.Printf("\n%d cores, supporting %d games\n", len(cores), game_count)
}

// core_label drops the jt prefix of the RBF name
func core_label(rbf string) string {
	return strings.TrimPrefix(rbf, "jt")
}

func find_longest_names(all_games jtcores) (core_len, game_len, set_len, zip_len int) {
	for corename, coregames := range all_games {
		core_len = max_length(core_label(corename), core_len)
		for _, info := range coregames {
			game_len = max_length(info.name, game_len)
			set_len = max_length(info.mame_set, set_len)
			zip_len = max_length(info.zip, zip_len)
		}
	}
	return core_len, game_len, set_len, zip_len
}

func max_length(name string, previous_max int) int {
	name_length := len(name)
	if name_length > previous_max {
		return name_length
	} else {
		return previous_max
	}
}

func make_format_string(core_len, game_len, set_len, zip_len int, include_zip bool) string {
	if include_zip {
		return fmt.Sprintf("| %%-%ds | %%-%ds | %%-%ds | %%-%ds |\n", core_len, game_len, set_len, zip_len)
	} else {
		return fmt.Sprintf("| %%-%ds | %%-%ds | %%-%ds |\n", core_len, game_len, set_len)
	}
}

func print_header(format string, include_zip bool) {
	var header string
	if include_zip {
		header = fmt.Sprintf(format, "Core", "Game", "MAME set", "ZIP files")
	} else {
		header = fmt.Sprintf(format, "Core", "Game", "MAME set")
	}
	dashline := make([]rune, len(header))
	for k, _ := range dashline {
		if header[k] == '|' || header[k] == '\n' {
			dashline[k] = rune(header[k])
		} else {
			dashline[k] = '-'
		}
	}
	fmt.Print(header)
	fmt.Print(string(dashline))
}
