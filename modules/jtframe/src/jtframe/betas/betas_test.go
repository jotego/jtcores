/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package betas

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func use_key_folder(t *testing.T) (folder string, warnings *bytes.Buffer) {
	folder = t.TempDir()
	t.Setenv("JTUTIL", folder)
	t.Setenv("JTROOT", folder)
	Init()
	warnings = &bytes.Buffer{}
	old := warn_out
	warn_out = warnings
	t.Cleanup(func() { warn_out = old; key_cache = nil; key_path = "" })
	return folder, warnings
}

func TestKeyFromFile(t *testing.T) {
	folder, warnings := use_key_folder(t)
	if e := os.WriteFile(filepath.Join(folder, "beta.bin"), []byte{1, 2, 0, 0}, 0644); e != nil {
		t.Fatal(e)
	}
	md5sum, crcsum, key, e := Key()
	if e != nil {
		t.Fatal(e)
	}
	if key != 0x201 || md5sum == "" || crcsum == "" {
		t.Errorf("wrong key %X %s %s", key, md5sum, crcsum)
	}
	if warnings.Len() != 0 {
		t.Errorf("unexpected warning: %s", warnings)
	}
}

// A random key is announced, and kept for the rest of the run
func TestRandomKeyWarns(t *testing.T) {
	_, warnings := use_key_folder(t)
	_, _, key0, e := Key()
	if e != nil {
		t.Fatal(e)
	}
	if !strings.Contains(warnings.String(), "random") {
		t.Errorf("expected a warning about the random key, got %q", warnings)
	}
	_, _, key1, _ := Key()
	if key0 != key1 {
		t.Error("the random key changed within one run")
	}
}

func TestShortKeyFile(t *testing.T) {
	folder, _ := use_key_folder(t)
	if e := os.WriteFile(filepath.Join(folder, "beta.bin"), []byte{1, 2}, 0644); e != nil {
		t.Fatal(e)
	}
	if _, _, _, e := Key(); e == nil {
		t.Error("expected an error for a short key file")
	}
}

// Commands that do not use the key do not read it, nor warn about it
func TestInitDoesNotReadKey(t *testing.T) {
	_, warnings := use_key_folder(t)
	if key_cache != nil || warnings.Len() != 0 {
		t.Error("Init read the beta key")
	}
}
