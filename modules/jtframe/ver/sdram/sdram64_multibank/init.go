package main

import (
	"fmt"
	"os"
)

const (
	fileBytes = 32 * 1024
	seed      = uint64(0x5d64b4a7c3e19f21)
)

func next(state *uint64) byte {
	*state ^= *state << 13
	*state ^= *state >> 7
	*state ^= *state << 17
	return byte(*state >> 24)
}

func main() {
	state := seed
	for bank := 0; bank < 4; bank++ {
		buf := make([]byte, fileBytes)
		for i := range buf {
			buf[i] = next(&state)
		}
		name := fmt.Sprintf("sdram_bank%d.bin", bank)
		if err := os.WriteFile(name, buf, 0644); err != nil {
			panic(err)
		}
	}
}
