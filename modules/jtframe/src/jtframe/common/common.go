/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package common

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

func Must(e error) {
	if e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}

func ConfigFilePath(core, file string) (full_path string) {
	if core == "" {
		panic(fmt.Errorf("Blank core name not valid"))
	}
	return filepath.Join(os.Getenv("JTROOT"), "cores", core, "cfg", file)
}

func MakeJTpath(parts ...string) string {
	jtroot := os.Getenv("JTROOT")
	leaf := filepath.Join(parts...)
	return filepath.Join(jtroot, leaf)
}

func FindFileInFolders(fname string, all_paths []string) (string, error) {
	for _, path := range all_paths {
		fullpath := filepath.Join(path, fname)
		f, e := os.Open(fullpath)
		f.Close()
		if e == nil {
			return fullpath, nil
		}
	}
	return "", fmt.Errorf("Error cannot find file %s", fname)
}

func FileExists(fname string) bool {
	f, e := os.Open(fname)
	f.Close()
	return e == nil
}

// Now returns the current time, or the time set in SOURCE_DATE_EPOCH
// (seconds since the Unix epoch, as defined by reproducible-builds.org)
// An invalid SOURCE_DATE_EPOCH value is a fatal error
func Now() time.Time {
	t, e := source_date()
	Must(e)
	return t
}

func source_date() (time.Time, error) {
	epoch := os.Getenv("SOURCE_DATE_EPOCH")
	if epoch == "" {
		return time.Now(), nil
	}
	n, e := strconv.ParseInt(epoch, 10, 64)
	if e != nil || !source_date_re.MatchString(epoch) {
		return time.Time{}, fmt.Errorf("Invalid SOURCE_DATE_EPOCH value %q", epoch)
	}
	return time.Unix(n, 0).UTC(), nil
}

var source_date_re = regexp.MustCompile("^[0-9]+$")
var source_commit_re = regexp.MustCompile("^[0-9a-fA-F]{7,40}$")

// source_commit returns the commit set in JTFRAME_SOURCE_COMMIT
// or an empty string if the variable is not set
func source_commit() (string, error) {
	commit := os.Getenv("JTFRAME_SOURCE_COMMIT")
	if commit == "" {
		return "", nil
	}
	if !source_commit_re.MatchString(commit) {
		return "", fmt.Errorf("Invalid JTFRAME_SOURCE_COMMIT value %q. "+
			"Use 7 to 40 hexadecimal digits", commit)
	}
	return strings.ToLower(commit[0:7]), nil
}

// returns the first 7 hex digits of the commit
// JTFRAME_SOURCE_COMMIT overrides the git commit
// An invalid JTFRAME_SOURCE_COMMIT value is a fatal error
func GetCommit() (string, error) {
	// fatal, not returned: callers such as msg ignore the error and would
	// fall back to git, which defeats the purpose of the override
	override, e := source_commit()
	Must(e)
	if override != "" {
		return override, nil
	}
	jtroot := os.Getenv("JTROOT")
	cmd := exec.Command("git", "-C", jtroot, "rev-parse", "HEAD")
	cmd.Env = clean_git_env(os.Environ())
	output, e := cmd.Output()
	if e != nil {
		return "0000000", fmt.Errorf("%s\n%s\n", string(output), e.Error())
	}
	commit := string(output)
	return commit[0:7], nil
}

func clean_git_env(env []string) []string {
	local := map[string]bool{
		"GIT_ALTERNATE_OBJECT_DIRECTORIES": true,
		"GIT_CONFIG":                       true,
		"GIT_CONFIG_PARAMETERS":            true,
		"GIT_CONFIG_COUNT":                 true,
		"GIT_OBJECT_DIRECTORY":             true,
		"GIT_DIR":                          true,
		"GIT_WORK_TREE":                    true,
		"GIT_IMPLICIT_WORK_TREE":           true,
		"GIT_GRAFT_FILE":                   true,
		"GIT_INDEX_FILE":                   true,
		"GIT_NO_REPLACE_OBJECTS":           true,
		"GIT_REPLACE_REF_BASE":             true,
		"GIT_PREFIX":                       true,
		"GIT_SHALLOW_FILE":                 true,
		"GIT_COMMON_DIR":                   true,
	}
	clean := make([]string, 0, len(env))
	for _, each := range env {
		name := each
		if before, _, ok := strings.Cut(each, "="); ok {
			name = before
		}
		if !local[name] {
			clean = append(clean, each)
		}
	}
	return clean
}

func ShowErrors(all_errors ...error) {
	for _, e := range all_errors {
		if e == nil {
			continue
		}
		fmt.Println(e)
	}
}

func JoinErrors(all_errors ...error) error {
	var sb strings.Builder
	for _, e := range all_errors {
		if e != nil {
			if sb.Len() > 0 {
				sb.WriteString("\n")
			}
			sb.WriteString(e.Error())
		}
	}
	if sb.Len() > 0 {
		return errors.New(sb.String())
	} else {
		return nil
	}
}

// Targets lists the target platforms, one per folder in $JTFRAME/target
func Targets() ([]string, error) {
	entries, e := os.ReadDir(filepath.Join(os.Getenv("JTFRAME"), "target"))
	if e != nil {
		return nil, e
	}
	var targets []string
	for _, each := range entries {
		if each.IsDir() {
			targets = append(targets, each.Name())
		}
	}
	return targets, nil
}
