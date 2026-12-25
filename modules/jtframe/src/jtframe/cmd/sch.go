/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-1-2023 */

package cmd

import (
	"errors"
	"fmt"
	"io/fs"
	"jotego/jtframe/common"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"

	"github.com/spf13/cobra"
	"gopkg.in/yaml.v2"
)

type schematic_export struct {
	jtbin, dryrun, index_only bool
	output                    string
	projects                  []schematic_project
}

type schematic_project struct {
	Project string
	Title   string
}

func (p *schematic_project) UnmarshalYAML(decode func(any) error) error {
	if err := decode(&p.Project); err == nil {
		return nil
	}
	type entry schematic_project
	return decode((*entry)(p))
}

var schematic_job schematic_export

var schCmd = &cobra.Command{
	Use:   "sch [core-name...]",
	Short: "Produces PDF views of the schematics associated with a core in the release/sch folder",
	Long:  man_blurb("jtframe-sch", "Export schematic PDFs for one or more cores."),
	Run:   run_sch,
	Args:  cobra.ArbitraryArgs,
}

func init() {
	rootCmd.AddCommand(schCmd)
	flag := schCmd.Flags()
	flag.BoolVarP(&schematic_job.jtbin, "git", "g", false, "Save files to $JTBIN/sch")
	flag.BoolVar(&schematic_job.index_only, "index-only", false, "Rebuild the JTBIN index from existing PDFs without running KiCad")
	flag.BoolVar(&schematic_job.dryrun, "dryrun", false, "Only show what will be done")
}

func run_sch(cmd *cobra.Command, args []string) {
	job := schematic_job
	if job.index_only && (!job.jtbin || len(args) != 0) {
		Must(errors.New("--index-only requires --git and no core names"))
	}
	job.output = filepath.Join(os.Getenv("JTROOT"), "release", "sch")
	if job.jtbin {
		if os.Getenv("JTBIN") == "" {
			Must(errors.New("set JTBIN before using --git"))
		}
		job.output = filepath.Join(os.Getenv("JTBIN"), "sch")
	}
	Must(job.collect(args))
	if !job.index_only {
		Must(job.export())
	}
	if job.jtbin && len(args) == 0 && !job.dryrun {
		Must(job.write_index())
	}
}

func (job *schematic_export) collect(cores []string) error {
	if len(cores) == 0 {
		entries, err := os.ReadDir(common.CoresDir())
		if err != nil {
			return err
		}
		for _, entry := range entries {
			if entry.IsDir() {
				cores = append(cores, entry.Name())
			}
		}
	}
	outputs := make(map[string]string)
	for _, core := range cores {
		folder := common.CorePath(core, "sch")
		projects, err := job.select_projects(folder)
		if err != nil {
			return err
		}
		for _, project := range projects {
			key := strings.ToLower(project.pdf_name())
			if previous, found := outputs[key]; job.jtbin && found {
				return fmt.Errorf("conflicting PDF output for %s and %s", previous, project.Project)
			}
			outputs[key] = project.Project
			job.projects = append(job.projects, project)
		}
	}
	return nil
}

func (job *schematic_export) select_projects(folder string) ([]schematic_project, error) {
	if job.jtbin {
		manifest := filepath.Join(folder, "publish.yaml")
		data, err := os.ReadFile(manifest)
		if err == nil {
			return read_projects(manifest, data)
		}
		if !errors.Is(err, fs.ErrNotExist) {
			return nil, err
		}
	}
	var projects []schematic_project
	err := filepath.WalkDir(folder, func(path string, entry fs.DirEntry, err error) error {
		if path == folder && errors.Is(err, fs.ErrNotExist) {
			return nil
		}
		if err != nil {
			return err
		}
		if !entry.IsDir() && strings.HasSuffix(entry.Name(), ".kicad_pro") {
			projects = append(projects, schematic_project{Project: path})
		}
		return nil
	})
	return projects, err
}

func read_projects(manifest string, data []byte) ([]schematic_project, error) {
	var projects []schematic_project
	if err := yaml.UnmarshalStrict(data, &projects); err != nil {
		return nil, fmt.Errorf("%s: %w", manifest, err)
	}
	if projects == nil {
		return nil, fmt.Errorf("%s: expected a list of KiCad projects", manifest)
	}
	for i := range projects {
		name := projects[i].Project
		if !fs.ValidPath(name) || !strings.HasSuffix(name, ".kicad_pro") {
			return nil, fmt.Errorf("%s: invalid project %q", manifest, name)
		}
		project := filepath.Join(filepath.Dir(manifest), name)
		if _, err := os.Stat(project); err != nil {
			return nil, err
		}
		projects[i].Project = project
	}
	return projects, nil
}

func (p schematic_project) pdf_name() string {
	return strings.TrimSuffix(filepath.Base(p.Project), ".kicad_pro") + ".pdf"
}

func (p schematic_project) source() string {
	return strings.TrimSuffix(p.Project, ".kicad_pro") + ".kicad_sch"
}

func (job *schematic_export) export() error {
	if !job.dryrun {
		if err := os.MkdirAll(job.output, 0776); err != nil {
			return err
		}
	}
	var wg sync.WaitGroup
	slots := make(chan struct{}, 4)
	results := make([]error, len(job.projects))
	for i, project := range job.projects {
		slots <- struct{}{}
		wg.Go(func() {
			defer func() { <-slots }()
			results[i] = job.export_pdf(project)
		})
	}
	wg.Wait()
	return errors.Join(results...)
}

func (job *schematic_export) export_pdf(project schematic_project) error {
	source := project.source()
	pdf := filepath.Join(job.output, project.pdf_name())
	cmd := exec.Command("kicad-cli", "sch", "export", "pdf", source, "--output", pdf)
	if verbose || job.dryrun {
		fmt.Println(strings.Join(cmd.Args, " "))
	}
	if job.dryrun {
		return nil
	}
	if out, err := cmd.CombinedOutput(); err != nil {
		return fmt.Errorf("%s: %w\n%s", source, err, out)
	}
	if verbose {
		fmt.Printf("- %s completed.\n", pdf)
	}
	return nil
}
