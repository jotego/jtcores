// Writes half.hex: a one-tap FIR with gain 0.5 (Q15)
package main

import (
	"fmt"
	"os"
)

func main() {
	f, e := os.Create("half.hex")
	if e != nil { panic(e) }
	defer f.Close()
	for k := 0; k < 512; k++ {
		v := 0
		if k == 0 { v = 0x4000 }
		fmt.Fprintf(f, "%04X\n", v)
	}
}
