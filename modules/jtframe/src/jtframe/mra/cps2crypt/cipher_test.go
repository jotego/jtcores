// SPDX-License-Identifier: BSD-3-Clause

package cps2crypt

import "testing"

func TestOpcodeCipher(t *testing.T) {
	// Synthetic key and input words, checked against the reference cipher.
	var key [20]byte
	for i := range key {
		key[i] = byte(i)
	}
	cipher := New(key)
	for _, test := range []struct {
		address      int
		plain, coded uint16
	}{
		{0, 0x1234, 0x9359},
		{2, 0xffff, 0x198c},
		{0x1234, 0xabcd, 0x80df},
		{0x21234, 0xabcd, 0x80df},
		{0x3ffffe, 0x3456, 0xc772},
		{0x400000, 0xbeef, 0xbeef},
	} {
		if got := cipher.Encrypt(test.plain, test.address); got != test.coded {
			t.Errorf("encrypt at %#x: got %#x, want %#x", test.address, got, test.coded)
		}
		if got := cipher.Decrypt(test.coded, test.address); got != test.plain {
			t.Errorf("decrypt at %#x: got %#x, want %#x", test.address, got, test.plain)
		}
	}
	if len(cipher.keys) != 4 {
		t.Errorf("derived %d address keys, want 4", len(cipher.keys))
	}
}
