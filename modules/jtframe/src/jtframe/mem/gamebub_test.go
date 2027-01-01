// SPDX-License-Identifier: GPL-3.0-or-later

package mem

import (
	"strings"
	"testing"

	"jotego/jtframe/macros"
)

func TestGamebubRAMMap(t *testing.T) {
	t.Cleanup(macros.Backup())
	t.Setenv("JTFRAME_SOURCE_COMMIT", "0123abcd")
	for _, core := range []string{"outrun", "rungun", "gng"} {
		t.Run(core, func(t *testing.T) {
			if err := macros.MakeMacros(core, "gamebub"); err != nil {
				t.Fatal(err)
			}
			var cfg MemConfig
			if err := ParseFile(core, "mem.yaml", &cfg); err != nil {
				t.Fatal(err)
			}
			var out strings.Builder
			cfg.writeGamebubRAMMap(&out)
			got := out.String()
			if core == "outrun" {
				if strings.Count(got, "BANK==") != 2 ||
					!strings.Contains(got, "BANK==0 && addr[21:2]>=20'h40000 && addr[21:2]<=20'h41fff") ||
					!strings.Contains(got, "BANK==0 && addr[21:2]>=20'h60000 && addr[21:2]<=20'h60fff") {
					t.Fatal(got)
				}
			} else if strings.Contains(got, "BANK==") {
				t.Fatalf("expected ROM-only SDRAM, got %s", got)
			}
		})
	}
}

func TestGamebubRAMMapFallback(t *testing.T) {
	var cfg MemConfig
	cfg.SDRAM.Banks = []SDRAMBank{
		{Buses: []SDRAMBus{{Rw: true, Addr_width: 15, Offset: "unknown_offset"}}},
		{Buses: []SDRAMBus{{Rw: true, Addr_width: 14, Offset: "22'h3fffff"}}},
		{Buses: []SDRAMBus{{Rw: true, Addr_width: 15, Data_width: 16}}},
		{Buses: []SDRAMBus{{Rw: true, Addr_width: 15, Data_width: 8}}},
	}
	var out strings.Builder
	cfg.writeGamebubRAMMap(&out)
	if !strings.Contains(out.String(), "|| BANK==0\n    || BANK==1\n") ||
		!strings.Contains(out.String(), "BANK==2 && addr[21:2]>=20'h00000 && addr[21:2]<=20'h00fff") ||
		!strings.Contains(out.String(), "BANK==3 && addr[21:2]>=20'h00000 && addr[21:2]<=20'h01fff") {
		t.Fatal(out.String())
	}
}
