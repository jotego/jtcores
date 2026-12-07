/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package common

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func Test_ConfigFilePath(t *testing.T) {
	cfg := ConfigFilePath("gng", "mem.yaml")
	expected := filepath.Join(os.Getenv("JTROOT"), "cores", "gng", "cfg", "mem.yaml")
	if cfg != expected {
		t.Errorf("Path mismatch %s != %s", cfg, expected)
	}

	cfg = ConfigFilePath("1942", "")
	expected = filepath.Join(os.Getenv("JTROOT"), "cores", "1942", "cfg")
	if cfg != expected {
		t.Errorf("Path mismatch %s != %s", cfg, expected)
	}
}

func Test_FindFileInFolders(t *testing.T) {
	jtframe_path := os.Getenv("JTFRAME")
	cores_path := filepath.Join(os.Getenv("CORES"), "1942", "cfg")
	search_paths := []string{jtframe_path, cores_path}
	path, e := FindFileInFolders("files.yaml", search_paths)
	if e != nil {
		t.Error(e)
	}
	if path == "" {
		t.Errorf("File not found!")
	}
	if !FileExists(path) {
		t.Errorf("File does not exist")
	}

	// not a recursive search:
	cores_path = filepath.Join(os.Getenv("CORES"))
	search_paths = []string{jtframe_path, cores_path}
	path, e = FindFileInFolders("files.yaml", search_paths)
	if e == nil {
		t.Errorf("The search should have failed")
	}
	if path != "" {
		t.Errorf("File should not be found!")
	}
}

func Test_MakeJTpath(t *testing.T) {
	old_jtroot := os.Getenv("JTROOT")
	jtroot := "/jtdev"
	os.Setenv("JTROOT", jtroot)
	got := MakeJTpath("doc", "mame.xml")
	exp := filepath.Join(jtroot, "doc", "mame.xml")
	if got != exp {
		t.Errorf("got %s, wanted %s", got, exp)
	}

	got = MakeJTpath("a", "b", "c", "d")
	exp = filepath.Join(jtroot, "a", "b", "c", "d")
	if got != exp {
		t.Errorf("got %s, wanted %s", got, exp)
	}

	os.Setenv("JTROOT", old_jtroot)
}

func Test_JoinErrors(t *testing.T) {
	e := JoinErrors(nil)
	if e != nil {
		t.Errorf("nil input must produce nil output")
	}
	e = JoinErrors(nil, nil, nil)
	if e != nil {
		t.Errorf("nil input must produce nil output")
	}

	e1 := fmt.Errorf("one error")
	e = JoinErrors(e1)
	if e == nil {
		t.Errorf("blank output for non-nil input")
	} else {
		if e.Error() != e1.Error() {
			t.Errorf("wrong output for single error")
		}
	}

	e = JoinErrors(nil, e1)
	if e == nil {
		t.Errorf("blank output for non-nil input")
	} else {
		if e.Error() != e1.Error() {
			t.Errorf("wrong output for single error")
		}
	}

	e2 := fmt.Errorf("Another one")
	e = JoinErrors(e1, e2)
	if e == nil {
		t.Errorf("blank output for non-nil input")
	} else {
		if e.Error() != "one error\nAnother one" {
			t.Errorf("wrong output for double error")
		}
	}
}
func Test_source_date(t *testing.T) {
	t.Setenv("SOURCE_DATE_EPOCH", "")
	before := time.Now()
	got, e := Now()
	if e != nil {
		t.Fatal(e)
	}
	if got.Before(before) || got.After(time.Now()) {
		t.Errorf("Unset SOURCE_DATE_EPOCH must give the current time. Got %v", got)
	}
	t.Setenv("SOURCE_DATE_EPOCH", "1700000000")
	got, e = Now()
	if e != nil {
		t.Fatal(e)
	}
	if got.Unix() != 1700000000 || got.Location() != time.UTC {
		t.Errorf("Got %v, wanted 1700000000 UTC", got)
	}
	for _, bad := range []string{"abc", "1.5", "0x10", " 12", "+12", "-1", "99999999999999999999"} {
		t.Setenv("SOURCE_DATE_EPOCH", bad)
		_, e = Now()
		if e == nil {
			t.Errorf("SOURCE_DATE_EPOCH=%q must be rejected", bad)
		}
	}
}

func Test_source_commit(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "")
	got, e := source_commit()
	if e != nil || got != "" {
		t.Errorf("Unset override must give no commit. Got %q, %v", got, e)
	}
	t.Setenv("JTFRAME_SOURCE_COMMIT", "ABCDEF0123456789abcdef0123456789abcdef01")
	got, e = source_commit()
	if e != nil || got != "abcdef0" {
		t.Errorf("Got %q, %v. Wanted abcdef0", got, e)
	}
	commit, e := GetCommit()
	if e != nil || commit != "abcdef0" {
		t.Errorf("GetCommit does not follow the override. Got %q", commit)
	}
	for _, bad := range []string{"abc", "abcdefg", "123456789012345678901234567890123456789012"} {
		t.Setenv("JTFRAME_SOURCE_COMMIT", bad)
		_, e = source_commit()
		if e == nil {
			t.Errorf("JTFRAME_SOURCE_COMMIT=%q must be rejected", bad)
		}
		if _, e = GetCommit(); e == nil {
			t.Errorf("GetCommit must return an error for JTFRAME_SOURCE_COMMIT=%q", bad)
		}
		if e = CheckSourceEnv(); e == nil {
			t.Errorf("CheckSourceEnv must reject JTFRAME_SOURCE_COMMIT=%q", bad)
		}
	}
}

func Test_GetCommit_git(t *testing.T) {
	t.Setenv("JTFRAME_SOURCE_COMMIT", "")
	cmd := exec.Command("git", "-C", os.Getenv("JTROOT"), "rev-parse", "--short=7", "HEAD")
	ref, e := cmd.Output()
	if e != nil {
		t.Skip("JTROOT is not a git checkout")
	}
	got, e := GetCommit()
	if e != nil {
		t.Fatal(e)
	}
	if got != strings.TrimSpace(string(ref)) {
		t.Errorf("Got %s, wanted %s", got, ref)
	}
}
