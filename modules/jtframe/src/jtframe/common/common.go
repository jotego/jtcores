/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package common

import (
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// RequiredEnv lists the environment variables that jtframe needs
var RequiredEnv = []string{"JTROOT", "JTFRAME", "CORES", "MODULES", "JTBIN"}

// CheckEnv reports the variables of RequiredEnv that are not set
func CheckEnv() error {
	var missing []string
	for _, each := range RequiredEnv {
		if os.Getenv(each) == "" {
			missing = append(missing, each)
		}
	}
	if len(missing) == 0 {
		return nil
	}
	return fmt.Errorf("Define and export the environment variables %s",
		strings.Join(missing, ", "))
}

// CoresDir is the folder that holds all cores
func CoresDir() string {
	return os.Getenv("CORES")
}

// CorePath joins parts to the folder of the given core
func CorePath(core string, parts ...string) string {
	return filepath.Join(append([]string{CoresDir(), core}, parts...)...)
}

// FrameworkPath joins parts to the JTFRAME folder
func FrameworkPath(parts ...string) string {
	return filepath.Join(append([]string{os.Getenv("JTFRAME")}, parts...)...)
}

func ConfigFilePath(core, file string) (full_path string) {
	if core == "" {
		panic(fmt.Errorf("Blank core name not valid"))
	}
	return CorePath(core, "cfg", file)
}

// Root returns the JTROOT folder
func Root() (string, error) {
	if root := os.Getenv("JTROOT"); root != "" {
		return root, nil
	}
	return "", fmt.Errorf("JTROOT must be defined")
}

// Jotego returns the private support-files folder
func Jotego() (string, error) {
	if jotego := os.Getenv("JOTEGO"); jotego != "" {
		return jotego, nil
	}
	return "", fmt.Errorf("JOTEGO must name the private support-files directory")
}

// MameROMs is the default MAME ROM folder, ~/.mame/roms
func MameROMs() string {
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".mame", "roms")
}

// MkdirTemp creates a new folder for temporary work under the temporary
// root ($TMPDIR, or /tmp when it is not set)
func MkdirTemp(pattern string) (string, error) {
	return os.MkdirTemp(os.TempDir(), pattern)
}

// IncludedFile resolves an include entry of a cfg YAML file, where core
// defaults to the including core and file to mem.yaml. ok is false for
// blank entries
func IncludedFile(core, inc_core, inc_file string) (string, string, bool) {
	if inc_core == "" && inc_file == "" {
		return "", "", false
	}
	if inc_file == "" {
		inc_file = "mem.yaml"
	}
	if inc_core == "" {
		inc_core = core
	}
	return inc_core, inc_file, true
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

// CopyFile copies src to dst, creating dst with perm if it does not exist
func CopyFile(src, dst string, perm os.FileMode) error {
	in, e := os.Open(src)
	if e != nil {
		return e
	}
	defer in.Close()
	out, e := os.OpenFile(dst, os.O_CREATE|os.O_TRUNC|os.O_WRONLY, perm)
	if e != nil {
		return e
	}
	_, e = io.Copy(out, in)
	if close_e := out.Close(); e == nil {
		e = close_e
	}
	return e
}

func FileExists(fname string) bool {
	f, e := os.Open(fname)
	f.Close()
	return e == nil
}

// Now returns the current time, or the time set in SOURCE_DATE_EPOCH
// (seconds since the Unix epoch, as defined by reproducible-builds.org)
// An invalid SOURCE_DATE_EPOCH value is an error
func Now() (time.Time, error) {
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

// CheckSourceEnv validates SOURCE_DATE_EPOCH and JTFRAME_SOURCE_COMMIT,
// for callers that ignore the git errors of GetCommit
func CheckSourceEnv() error {
	if _, e := Now(); e != nil {
		return e
	}
	_, e := source_commit()
	return e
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
// An invalid JTFRAME_SOURCE_COMMIT value is an error, see CheckSourceEnv
func GetCommit() (string, error) {
	override, e := source_commit()
	if e != nil {
		return "", e
	}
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

// JoinErrors joins the errors that are not nil, one per line
func JoinErrors(all_errors ...error) error {
	return errors.Join(all_errors...)
}

// Targets lists the target platforms, one per folder in $JTFRAME/target
func Targets() ([]string, error) {
	entries, e := os.ReadDir(FrameworkPath("target"))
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
