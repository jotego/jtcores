/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import (
	"bytes"
	"testing"
	"testing/iotest"
)

func TestDrop1_short_reads(t *testing.T) {
	var out bytes.Buffer
	in := iotest.OneByteReader(bytes.NewReader([]byte{1, 2, 3, 4, 5}))
	if e := drop1(in, &out, false, 4); e != nil {
		t.Fatal(e)
	}
	if !bytes.Equal(out.Bytes(), []byte{2, 4, 0, 0}) {
		t.Fatalf("upper bytes: %v", out.Bytes())
	}
	out.Reset()
	in = iotest.OneByteReader(bytes.NewReader([]byte{1, 2, 3, 4, 5}))
	if e := drop1(in, &out, true, 0); e != nil {
		t.Fatal(e)
	}
	if !bytes.Equal(out.Bytes(), []byte{1, 3, 5}) {
		t.Fatalf("lower bytes: %v", out.Bytes())
	}
}
