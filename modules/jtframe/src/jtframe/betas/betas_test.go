/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package betas

import (
	"bytes"
	"crypto/md5"
	"fmt"
	"hash/crc32"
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

func write_key(t *testing.T, folder string, data []byte) {
	t.Helper()
	if e := os.WriteFile(filepath.Join(folder, "beta.bin"), data, 0644); e != nil {
		t.Fatal(e)
	}
}

func TestKeyFromFile(t *testing.T) {
	folder, warnings := use_key_folder(t)
	data := make([]byte, KEY_FILE_LEN)
	for k := range data {
		data[k] = byte(k + 1)
	}
	write_key(t, folder, data)
	md5sum, crcsum, key, e := Key()
	if e != nil {
		t.Fatal(e)
	}
	if key != 0x04030201 {
		t.Errorf("wrong key %X", key)
	}
	if want := fmt.Sprintf("%x", md5.Sum(data)); md5sum != want {
		t.Errorf("got MD5 %s, expected %s", md5sum, want)
	}
	if want := fmt.Sprintf("%x", crc32.ChecksumIEEE(data)); crcsum != want {
		t.Errorf("got CRC %s, expected %s", crcsum, want)
	}
	if warnings.Len() != 0 {
		t.Errorf("unexpected warning: %s", warnings)
	}
}

func TestOldKeyFileWarns(t *testing.T) {
	folder, warnings := use_key_folder(t)
	write_key(t, folder, []byte{1, 2, 0, 0})
	_, _, key, e := Key()
	if e != nil {
		t.Fatal(e)
	}
	if key != 0x201 {
		t.Errorf("wrong key %X", key)
	}
	if !strings.Contains(warnings.String(), "jtbeta") {
		t.Errorf("expected a warning about the old key file, got %q", warnings)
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
	if got := len(make_random_key()); got != KEY_FILE_LEN {
		t.Errorf("the random key has %d bytes, expected %d", got, KEY_FILE_LEN)
	}
	_, _, key1, _ := Key()
	if key0 != key1 {
		t.Error("the random key changed within one run")
	}
}

func TestWrongKeyFileLength(t *testing.T) {
	for _, size := range []int{0, 2, 5, KEY_FILE_LEN - 1, KEY_FILE_LEN + 1} {
		folder, _ := use_key_folder(t)
		write_key(t, folder, make([]byte, size))
		if _, _, _, e := Key(); e == nil {
			t.Errorf("expected an error for a key file of %d bytes", size)
		}
	}
}

// Commands that do not use the key do not read it, nor warn about it
func TestInitDoesNotReadKey(t *testing.T) {
	_, warnings := use_key_folder(t)
	if key_cache != nil || warnings.Len() != 0 {
		t.Error("Init read the beta key")
	}
}
