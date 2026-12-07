/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 6-12-2026 */

package regression

import (
	"archive/tar"
	"bytes"
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// fake_ssh puts an ssh script on PATH that logs its arguments and writes
// the file named by FAKE_SSH_OUT to its standard output
func fake_ssh(t *testing.T, stdout []byte) (calls string) {
	dir := t.TempDir()
	calls = filepath.Join(dir, "calls")
	out := filepath.Join(dir, "out")
	if e := os.WriteFile(out, stdout, 0644); e != nil {
		t.Fatal(e)
	}
	script := "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$FAKE_SSH_CALLS\"\ncat \"$FAKE_SSH_OUT\"\n"
	if e := os.WriteFile(filepath.Join(dir, "ssh"), []byte(script), 0755); e != nil {
		t.Fatal(e)
	}
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("FAKE_SSH_CALLS", calls)
	t.Setenv("FAKE_SSH_OUT", out)
	t.Setenv("MISTERPASSWD", "")
	return calls
}

func make_tar(t *testing.T, files map[string]string, typeflag byte) []byte {
	var buf bytes.Buffer
	tw := tar.NewWriter(&buf)
	for name, data := range files {
		hdr := &tar.Header{Name: name, Mode: 0644, Size: int64(len(data)), Typeflag: typeflag}
		if typeflag != tar.TypeReg {
			hdr.Size = 0
		}
		if e := tw.WriteHeader(hdr); e != nil {
			t.Fatal(e)
		}
		if typeflag == tar.TypeReg {
			tw.Write([]byte(data))
		}
	}
	tw.Close()
	return buf.Bytes()
}

func TestSSHBoardUsesSiteUser(t *testing.T) {
	calls := fake_ssh(t, nil)
	site := DefaultSite()
	site.SSHUser = "admin"
	b := new_ssh_board("board1.local", t.TempDir(), site)
	if e := b.Clean(context.Background(), "gng"); e != nil {
		t.Fatal(e)
	}
	data, _ := os.ReadFile(calls)
	if !strings.Contains(string(data), "-l admin board1.local rm -rf /tmp/jtcap/'gng'") {
		t.Fatalf("unexpected ssh call: %s", data)
	}
}

func TestSSHBoardFetchKeepsCaptureFiles(t *testing.T) {
	fake_ssh(t, make_tar(t, map[string]string{"00001.png": "png", "audio.pcm": "pcm"}, tar.TypeReg))
	b := new_ssh_board("board1.local", t.TempDir(), DefaultSite())
	dir := t.TempDir()
	if e := b.Fetch(context.Background(), "gng", dir); e != nil {
		t.Fatal(e)
	}
	for _, name := range []string{"00001.png", "audio.pcm"} {
		if _, e := os.Stat(filepath.Join(dir, name)); e != nil {
			t.Fatal(e)
		}
	}
}

func TestSSHBoardFetchRejectsUnexpectedEntries(t *testing.T) {
	cases := map[string][]byte{
		"path":    make_tar(t, map[string]string{"../x.png": "png"}, tar.TypeReg),
		"suffix":  make_tar(t, map[string]string{"run.sh": "sh"}, tar.TypeReg),
		"symlink": make_tar(t, map[string]string{"00001.png": ""}, tar.TypeSymlink),
	}
	for name, stream := range cases {
		t.Run(name, func(t *testing.T) {
			fake_ssh(t, stream)
			b := new_ssh_board("board1.local", t.TempDir(), DefaultSite())
			dir := t.TempDir()
			if e := b.Fetch(context.Background(), "gng", dir); e == nil || !strings.Contains(e.Error(), "unexpected") {
				t.Fatalf("expected a rejection, got %v", e)
			}
			if entries, _ := os.ReadDir(dir); len(entries) != 0 {
				t.Fatalf("files written: %v", entries)
			}
		})
	}
}

func TestSSHBoardMountCheck(t *testing.T) {
	calls := fake_ssh(t, nil)
	b := new_ssh_board("board1.local", t.TempDir(), DefaultSite()).(*ssh_board)
	if e := b.check_mount(context.Background()); e != nil {
		t.Fatal(e)
	}
	if _, e := os.Stat(calls); !os.IsNotExist(e) {
		t.Fatal("no mame_path must not run a mount check")
	}
	site := DefaultSite()
	site.MAMEPath = "/media/fat/cifs/games/mame"
	b = new_ssh_board("board1.local", t.TempDir(), site).(*ssh_board)
	if e := b.check_mount(context.Background()); e != nil {
		t.Fatal(e)
	}
	data, _ := os.ReadFile(calls)
	if !strings.Contains(string(data), "d='/media/fat/cifs/games/mame'; [ ! -d $d ] || mountpoint -q $d") {
		t.Fatalf("unexpected mount check: %s", data)
	}
}
