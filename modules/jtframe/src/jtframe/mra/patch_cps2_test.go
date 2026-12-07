/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"bytes"
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"testing"

	"jotego/jtframe/mra/cps2crypt"
)

func TestCPS2PatchOmitsUnchangedBytes(t *testing.T) {
	job := cps2Job{setname: "test"}
	cipher := cps2crypt.New([20]byte{})
	address := 0x40
	stock := []uint16{0x1111, 0x2222, 0x3333, 0x4444, 0x5555}
	replacement := []uint16{0x1111, 0x2277, 0x3333, 0x8888, 0x9955}
	var stock_bytes, new_bytes, plain, assembled, want []byte
	for index, word := range stock {
		at := address + 2*index
		plain = binary.BigEndian.AppendUint16(plain, cipher.Decrypt(word, at))
		stock_bytes = binary.BigEndian.AppendUint16(stock_bytes, word)
		new_bytes = binary.BigEndian.AppendUint16(new_bytes, cipher.Decrypt(replacement[index], at))
		assembled = binary.LittleEndian.AppendUint16(assembled, word)
		want = binary.LittleEndian.AppendUint16(want, replacement[index])
	}
	job.stock = append(make([]byte, address), stock_bytes...)
	if err := job.verify_edit(&cipher, &address, fmt.Sprintf("%x", sha256.Sum256(plain)), new_bytes); err != nil {
		t.Fatal(err)
	}
	if len(job.patches) != 3 || job.patches[0].Offset != address+2 ||
		job.patches[1].Offset != address+6 || job.patches[2].Offset != address+9 {
		t.Fatalf("wrong spans after skipping unchanged bytes: %+v", job.patches)
	}
	overlap := address + 4
	if err := job.verify_edit(&cipher, &overlap, fmt.Sprintf("%x", sha256.Sum256(plain[4:6])), []byte{0x12, 0x34}); err == nil {
		t.Fatal("accepted a replacement overlapping an unchanged part of a prior edit")
	}
	for _, patch := range job.patches {
		for index, value := range rawdata2bytes(patch.Data) {
			at := patch.Offset - address + index
			if assembled[at] == value {
				t.Fatalf("patch publishes an unchanged byte at %#x", at+address)
			}
			assembled[at] = value
		}
	}
	if !bytes.Equal(assembled, want) {
		t.Fatalf("patched ROM %x, want %x", assembled, want)
	}
}
