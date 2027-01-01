/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-1-2025 */

package betas

import (
	"crypto/rand"
	"encoding/binary"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"

	"crypto/md5"
	"hash/crc32"

	"gopkg.in/yaml.v2"
)

const (
	KEY_FILE_LEN = 32
	old_file_len = 4
)

type BetaCores map[string][]string

var all BetaCores
var verbose bool

type beta_key struct {
	md5sum, crcsum string
	key            uint32
}

var key_cache *beta_key
var key_path string // resolved by Init, before any command changes folder
var warn_out io.Writer = os.Stderr

func (this BetaCores) isBetaFor(core, target string) bool {
	vv, f := this[core]
	if !f {
		return false
	}
	return slices.Contains(vv, target)
}

func IsBetaFor(core, target string) bool {
	return all.isBetaFor(core, target)
}

func ListBetas() BetaCores {
	fp := filepath.Join(os.Getenv("JTROOT"), ".beta.yaml")
	buf, e := os.ReadFile(fp)
	betas := make(BetaCores)
	if e != nil {
		if verbose {
			fmt.Println(e)
		}
	} else {
		yaml.Unmarshal(buf, betas)
	}
	return betas
}

// Key returns the beta key and the checksums that the MRA files carry. The
// key is read from $JTUTIL/beta.bin the first time it is needed. Without that
// file, a random key is used, so the build only unlocks with its own MRA
func Key() (md5sum, crcsum string, key uint32, e error) {
	if key_cache == nil {
		key_cache, e = calc_beta_sums()
		if e != nil {
			return "", "", 0, e
		}
	}
	return key_cache.md5sum, key_cache.crcsum, key_cache.key, nil
}

func calc_beta_sums() (*beta_key, error) {
	betapath := key_path
	if betapath == "" {
		betapath = get_betakey_path()
	}
	buf, e := os.ReadFile(betapath)
	if e != nil {
		fmt.Fprintf(warn_out, "Warning: cannot read the beta key (%v). Using a random key\n", e)
		buf = make_random_key()
	}
	switch len(buf) {
	case KEY_FILE_LEN:
	case old_file_len:
		fmt.Fprintf(warn_out, "Warning: %s has only %d bytes, so the MRA checksums give the key away. Run jtbeta to renew it\n", betapath, len(buf))
	default:
		return nil, fmt.Errorf("the beta key %s is %d bytes long, it needs %d", betapath, len(buf), KEY_FILE_LEN)
	}
	return &beta_key{
		crcsum: make_crc32_string(buf),
		md5sum: make_md5_string(buf),
		key:    binary.LittleEndian.Uint32(buf),
	}, nil
}

func get_betakey_path() string {
	return filepath.Join(os.Getenv("JTUTIL"), "beta.bin")
}

func make_random_key() (buf []byte) {
	buf = make([]byte, KEY_FILE_LEN)
	rand.Read(buf)
	return buf
}

func make_crc32_string(buf []byte) string {
	return fmt.Sprintf("%x", crc32.ChecksumIEEE(buf))
}

func make_md5_string(buf []byte) string {
	return fmt.Sprintf("%x", md5.Sum(buf))
}

func Init() {
	verbose = false
	all = ListBetas()
	key_cache = nil
	key_path, _ = filepath.Abs(get_betakey_path())
}
