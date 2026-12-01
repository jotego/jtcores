// Writes the coefficient files of the jtframe_fir test
package main

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

func write(name string, c []int) {
	f, e := os.Create(name)
	if e != nil { panic(e) }
	for k := 0; k < 512; k++ {
		v := 0
		if k < len(c) { v = c[k] }
		fmt.Fprintf(f, "%04X\n", v&0xffff)
	}
	f.Close()
}

// csv applies the jtframe mem conversion: Q15, truncated
func csv(path string) []int {
	f, e := os.Open(path)
	if e != nil { panic(e) }
	defer f.Close()
	var c []int
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || line[0] == '#' { continue }
		v, e := strconv.ParseFloat(line, 64)
		if e != nil { panic(e) }
		c = append(c, int(v*0x7FFF))
	}
	return c
}

func main() {
	asym := make([]int, 127)
	for k := range asym {
		asym[k] = (k*37%61 - 30) * 211
	}
	asym[0], asym[126] = -7777, 6543
	write("asym.hex", asym)
	write("sat.hex", []int{0x7FFF, 0x7FFF})
	write("lp8k.hex", csv(filepath.Join(os.Getenv("JTFRAME"), "hdl", "sound", "fir_192k_8k.csv")))
}
