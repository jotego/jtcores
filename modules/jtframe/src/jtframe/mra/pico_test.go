package mra

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// unpack_pico follows jtframe_cheat_rom: four 18-bit words in nine bytes
func unpack_pico(data []byte) (words []int) {
	for k := 0; k+9 <= len(data); k += 9 {
		b := make([]int, 9)
		for j := range b {
			b[j] = int(data[k+j])
		}
		words = append(words,
			b[0]|b[1]<<8|(b[2]&3)<<16,
			b[2]>>2|b[3]<<6|(b[4]&0xf)<<14,
			b[4]>>4|b[5]<<4|(b[6]&0x3f)<<12,
			b[6]>>6|b[7]<<2|b[8]<<10)
	}
	return words
}

// Every instruction of the opbasm hex file reaches the packed binary
func Test_pico2hex_length(t *testing.T) {
	words := []int{0x01B00, 0x2B01B, 0x20060, 0x3FFFF, 0x12345, 0x00001, 0x20000, 0x2206C}
	var hex strings.Builder
	hex.WriteString("@00000000\n")
	for _, w := range words {
		fmt.Fprintf(&hex, "%05X\n", w)
	}
	fname := filepath.Join(t.TempDir(), "cheat.hex")
	if e := os.WriteFile(fname, []byte(hex.String()), 0644); e != nil {
		t.Fatal(e)
	}
	data := pico2hex(fname, 0)
	if len(data) != len(words)*9/4 {
		t.Fatalf("got %d bytes, expected %d", len(data), len(words)*9/4)
	}
	got := unpack_pico(data)
	for k, w := range words {
		if got[k] != w {
			t.Errorf("word %d: got %05X, expected %05X", k, got[k], w)
		}
	}
}
