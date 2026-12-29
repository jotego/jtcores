/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 14-6-2026 */

package cmd

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"jotego/jtframe/common"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"path"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/spf13/cobra"
)

const gh_build_workflow = "compile-custom.yaml"
const gh_build_poll_interval = 10 * time.Second

// GitHub may answer 404 for a run for a short while after workflow_dispatch
var gh_build_find_timeout = 60 * time.Second
var gh_build_find_interval = 5 * time.Second

var gh_build_run_not_found = errors.New("GitHub run not found")

var gh_build_ref string
var gh_build_batch bool
var gh_build_targets []string

var ghBuildCmd = &cobra.Command{
	Use:   "gh-build <core> [core...]",
	Short: "Run a remote GitHub FPGA build and download the artifact",
	Long: man_blurb("jtutil-gh-build", `Triggers the compile-custom GitHub Actions workflow for one or more
cores and a comma-separated target list, waits for the run to finish, and
downloads the matching release artifacts into $JTROOT/release.`),
	RunE: run_gh_build,
	Args: cobra.MinimumNArgs(1),
}

func init() {
	ghBuildCmd.Flags().BoolVar(&gh_build_batch, "batch", false, "Poll without full-screen terminal updates")
	ghBuildCmd.Flags().StringVar(&gh_build_ref, "ref", "", "Git ref that contains the workflow file")
	ghBuildCmd.Flags().StringSliceVarP(&gh_build_targets, "target", "t", nil, "Comma-separated list of FPGA targets")
	_ = ghBuildCmd.MarkFlagRequired("target")
	rootCmd.AddCommand(ghBuildCmd)
}

func run_gh_build(cmd *cobra.Command, args []string) error {
	cmd.SilenceUsage = true
	cfg, e := new_gh_build_config(args, gh_build_targets)
	if e != nil {
		return e
	}
	return cfg.run()
}

type gh_build_config struct {
	cores   []string
	targets []string
	release string
	run_id  string
	batch   bool
}

func new_gh_build_config(cores, targets []string) (*gh_build_config, error) {
	clean_cores := gh_build_clean_values(cores)
	e := gh_build_require_values(clean_cores, "core")
	if e != nil {
		return nil, e
	}
	clean_targets := gh_build_clean_values(targets)
	e = gh_build_require_values(clean_targets, "target")
	if e != nil {
		return nil, e
	}
	jtroot, e := common.Root()
	if e != nil {
		return nil, e
	}
	return &gh_build_config{
		cores:   clean_cores,
		targets: clean_targets,
		release: filepath.Join(jtroot, "release"),
		batch:   gh_build_batch,
	}, nil
}

func (cfg *gh_build_config) run() error {
	core_list := strings.Join(cfg.cores, ",")
	target_list := strings.Join(cfg.targets, ",")
	fmt.Printf("Triggering %s for %s on %s\n", gh_build_workflow, core_list, target_list)
	args := []string{"workflow", "run", gh_build_workflow, "-f", "core=" + core_list, "-f", "target=" + target_list}
	if gh_build_ref != "" {
		args = append(args, "--ref", gh_build_ref)
	}
	output, e := cfg.gh_output(args...)
	if e != nil {
		return e
	}
	cfg.run_id, e = gh_build_run_id(output)
	if e != nil {
		return e
	}
	fmt.Printf("Waiting for GitHub run %s\n", cfg.run_id)
	e = cfg.wait()
	if e != nil {
		return e
	}
	return cfg.download_all()
}

func (cfg *gh_build_config) download_all() error {
	work, e := common.MkdirTemp("jtutil-gh-build-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(work)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	var failed []error
	for _, core := range cfg.cores {
		for _, target := range cfg.targets {
			if ctx.Err() != nil {
				return errors.Join(append(failed, ctx.Err())...)
			}
			artifact := "release-" + target + "-" + core
			fmt.Printf("Downloading %s into %s\n", artifact, cfg.release)
			if e := cfg.download(filepath.Join(work, artifact), artifact); e != nil {
				failed = append(failed, fmt.Errorf("%s: %w", artifact, e))
			}
		}
	}
	return errors.Join(failed...)
}

func (cfg *gh_build_config) download(folder, artifact string) error {
	if e := cfg.gh_run("run", "download", cfg.run_id, "-n", artifact, "-D", folder); e != nil {
		return e
	}
	defer os.RemoveAll(folder)
	return cfg.copy_to_release(folder)
}

func (cfg *gh_build_config) copy_to_release(folder string) error {
	return filepath.WalkDir(folder, func(src string, entry fs.DirEntry, e error) error {
		if e != nil {
			return e
		}
		rel, e := filepath.Rel(folder, src)
		if e != nil {
			return e
		}
		dst := filepath.Join(cfg.release, rel)
		if entry.IsDir() {
			return os.MkdirAll(dst, 0775)
		}
		return common.CopyFile(src, dst, 0664)
	})
}

func (cfg *gh_build_config) wait() error {
	status, e := cfg.wait_for_run()
	if e != nil {
		return e
	}
	if cfg.batch {
		return cfg.wait_batch(status)
	}
	return cfg.gh_run("run", "watch", cfg.run_id, "--compact", "--exit-status", "--interval", "10")
}

// wait_for_run retries while GitHub still reports the new run as not found
func (cfg *gh_build_config) wait_for_run() (*gh_build_run_status, error) {
	deadline := time.Now().Add(gh_build_find_timeout)
	for {
		status, e := cfg.run_status()
		if !errors.Is(e, gh_build_run_not_found) {
			return status, e
		}
		if !time.Now().Before(deadline) {
			return nil, fmt.Errorf("%w after %v: run %s", gh_build_run_not_found, gh_build_find_timeout, cfg.run_id)
		}
		time.Sleep(gh_build_find_interval)
	}
}

func (cfg *gh_build_config) wait_batch(status *gh_build_run_status) error {
	seen := make(map[string]bool)
	for {
		if status == nil {
			var e error
			status, e = cfg.run_status()
			if e != nil {
				return e
			}
		}
		for _, job := range status.Jobs {
			if job.Status != "completed" || seen[job.Name] {
				continue
			}
			seen[job.Name] = true
			fmt.Printf("Completed: %s (%s)\n", job.Name, job.Conclusion)
		}
		if status.Status == "completed" {
			if status.Conclusion != "success" {
				return fmt.Errorf("GitHub run %s finished with conclusion %s", cfg.run_id, status.Conclusion)
			}
			return nil
		}
		status = nil
		time.Sleep(gh_build_poll_interval)
	}
}

func (cfg *gh_build_config) run_status() (*gh_build_run_status, error) {
	output, errout, e := cfg.gh_capture("run", "view", cfg.run_id, "--json", "status,conclusion,jobs")
	if e != nil {
		if strings.Contains(errout, "HTTP 404") {
			return nil, fmt.Errorf("%w: %v", gh_build_run_not_found, e)
		}
		os.Stderr.WriteString(errout)
		return nil, e
	}
	os.Stderr.WriteString(errout)
	var status gh_build_run_status
	e = json.Unmarshal([]byte(output), &status)
	if e != nil {
		return nil, e
	}
	return &status, nil
}

type gh_build_run_status struct {
	Status     string                `json:"status"`
	Conclusion string                `json:"conclusion"`
	Jobs       []gh_build_job_status `json:"jobs"`
}

type gh_build_job_status struct {
	Name       string `json:"name"`
	Status     string `json:"status"`
	Conclusion string `json:"conclusion"`
}

func (cfg *gh_build_config) gh_output(args ...string) (string, error) {
	cmd := exec.Command("gh", args...)
	cmd.Stderr = os.Stderr
	out, e := cmd.Output()
	if e != nil {
		return "", e
	}
	return string(out), nil
}

// gh_capture returns gh's stdout and stderr without printing them
func (cfg *gh_build_config) gh_capture(args ...string) (string, string, error) {
	var stdout, stderr bytes.Buffer
	cmd := exec.Command("gh", args...)
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	e := cmd.Run()
	return stdout.String(), stderr.String(), e
}

func (cfg *gh_build_config) gh_run(args ...string) error {
	cmd := exec.Command("gh", args...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}

func gh_build_require_values(values []string, label string) error {
	if len(values) == 0 {
		return fmt.Errorf("%s list must contain at least one value", label)
	}
	return nil
}

func gh_build_clean_values(values []string) []string {
	clean := make([]string, 0, len(values))
	for _, each := range values {
		each = strings.TrimSpace(each)
		if each != "" {
			clean = append(clean, each)
		}
	}
	return clean
}

func gh_build_run_id(output string) (string, error) {
	for field := range strings.FieldsSeq(output) {
		parsed, e := url.Parse(field)
		if e != nil || parsed.Host == "" {
			continue
		}
		if strings.Contains(parsed.Path, "/actions/runs/") {
			return path.Base(parsed.Path), nil
		}
	}
	return "", fmt.Errorf("could not find GitHub run id in gh workflow output")
}
