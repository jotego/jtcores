package sdram

import (
	"bytes"
	"maps"
	"os"
	"testing"

	"gopkg.in/yaml.v2"

	"jotego/jtframe/macros"
	"jotego/jtframe/mem"
	"jotego/jtframe/mra"
)

const regions_yaml = `
params:
  - { name: SND_OFFSET, value: "23'h100" }
download:
  prom: [ firmware ]
sdram:
  banks:
    - buses:
        - { name: main, addr_width: 8, region: maincpu }
        - { name: snd,  addr_width: 8, offset: SND_OFFSET, region: audiocpu }
    - buses:
        - { name: pcm, addr_width: 8, region: oki }
    - buses:
        - { name: obj0, addr_width: 12, data_width: 32, region: { name: gfx, interleave: 512 } }
    - buses:
        - { name: obj1, addr_width: 12, data_width: 32, region: { name: gfx, interleave: 512 } }
`

var regions_list = []string{"maincpu", "audiocpu", "oki", "gfx", "firmware"}

// ROM of 8 header bytes plus: maincpu 0-FF, audiocpu 100-1FF, oki 200-2FF,
// gfx 300-AFF, firmware B00-B3F. Header table in 256-byte units.
func regions_rom(starts []int) []byte {
	rom := make([]byte, 8+0xb40)
	for k := range rom {
		rom[k] = byte(k*7 + k>>8)
	}
	for k := range regions_list {
		w := 0xffff
		if k < len(starts) {
			w = starts[k]
		}
		rom[2*k], rom[2*k+1] = byte(w), byte(w>>8) // reverse=true: low byte first
	}
	return rom
}

func regions_setup(t *testing.T, extra map[string]string) (*mem.MemConfig, mra.HeaderOffset) {
	t.Helper()
	old := macros.CopyToMap()
	t.Cleanup(func() { macros.MakeFromMap(old) })
	m := map[string]string{"JTFRAME_HEADER": "8"}
	maps.Copy(m, extra)
	macros.MakeFromMap(m)
	var cfg mem.MemConfig
	if e := yaml.Unmarshal([]byte(regions_yaml), &cfg); e != nil {
		t.Fatal(e)
	}
	hinfo := mra.HeaderOffset{Bits: 8, Reverse: true, Regions: regions_list}
	if e := cfg.MakeRegionMap(regions_list); e != nil {
		t.Fatal(e)
	}
	return &cfg, hinfo
}

func read_bank(t *testing.T, k int) []byte {
	t.Helper()
	data, e := os.ReadFile(sdramBankName(k))
	if e != nil {
		t.Fatal(e)
	}
	return data
}

// bytes are swapped inside each 16-bit word, as for the legacy files
func at(bank []byte, addr int) byte { return bank[addr^1] }

func Test_extract_mapped_offset_prom_and_interleave(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, nil)
	rom := regions_rom([]int{0, 1, 2, 3, 0xb})
	if e := extract_mapped(cfg, hinfo, rom); e != nil {
		t.Fatal(e)
	}
	b0, b1, b2, b3 := read_bank(t, 0), read_bank(t, 1), read_bank(t, 2), read_bank(t, 3)
	if len(b0) != sdramBankSize() {
		t.Fatalf("bank 0 is %d bytes", len(b0))
	}
	for k := range 0x100 {
		if at(b0, k) != rom[8+k] {
			t.Fatalf("maincpu byte %X", k)
		}
		// audiocpu: file offset 100, SND_OFFSET is 100 words = 200 bytes
		if at(b0, 0x200+k) != rom[8+0x100+k] {
			t.Fatalf("audiocpu byte %X", k)
		}
		if at(b1, k) != rom[8+0x200+k] {
			t.Fatalf("oki byte %X", k)
		}
	}
	// the gap between maincpu and audiocpu stays empty
	for k := 0x100; k < 0x200; k++ {
		if b0[k] != 0 {
			t.Fatalf("bank 0 gap at %X", k)
		}
	}
	// gfx: 512-byte pieces dealt to banks 2 and 3 in turns
	for k := range 0x800 {
		piece, in := k>>9, k&0x1ff
		bank := b2
		if piece&1 != 0 {
			bank = b3
		}
		if at(bank, (piece>>1)<<9|in) != rom[8+0x300+k] {
			t.Fatalf("gfx byte %X", k)
		}
	}
	// PROM entry goes to its own file, unswapped, and not to the banks
	fw, e := os.ReadFile("firmware")
	if e != nil {
		t.Fatal(e)
	}
	if !bytes.Equal(fw, rom[8+0xb00:]) {
		t.Fatal("firmware content")
	}
	for _, b := range [][]byte{b0, b1, b2, b3} {
		if len(b) != sdramBankSize() {
			t.Fatal("bank size")
		}
	}
}

func Test_extract_mapped_optional_prom(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, map[string]string{"JTFRAME_HEADER": "16"})
	hinfo.Regions = append(hinfo.Regions, "extra")
	hinfo.Optional = []string{"extra"}
	cfg.Download.Prom = append(cfg.Download.Prom, "extra")
	if e := cfg.MakeRegionMap(hinfo.Regions); e != nil {
		t.Fatal(e)
	}
	// Use a full 16-byte header. The new PROM is at 0xc00, after firmware.
	rom := make([]byte, 16+0xc04)
	copy(rom, []byte{0, 0, 1, 0, 2, 0, 3, 0, 0xb, 0, 0xc, 0})
	copy(rom[16+0xb00:], []byte{0x19, 0x23})
	copy(rom[16+0xc00:], []byte{0x70, 0x2a, 0x4e, 0x75})
	if e := extract_mapped(cfg, hinfo, rom); e != nil {
		t.Fatal(e)
	}
	extra, e := os.ReadFile("extra")
	if e != nil {
		t.Fatal(e)
	}
	if !bytes.Equal(extra, rom[16+0xc00:]) {
		t.Fatal("optional PROM content")
	}

	rom[10], rom[11] = 0xff, 0xff
	stock := rom[:16+0xc00]
	if e := extract_mapped(cfg, hinfo, stock); e != nil {
		t.Fatal(e)
	}
	firmware, e := os.ReadFile("firmware")
	if e != nil {
		t.Fatal(e)
	}
	if !bytes.Equal(firmware, stock[16+0xb00:]) {
		t.Fatal("stock firmware content")
	}
	if _, e := os.Stat("extra"); !os.IsNotExist(e) {
		t.Fatalf("stale optional file: %v", e)
	}
}

func Test_extract_mapped_head_and_large(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, map[string]string{"JTFRAME_SDRAM_LARGE": "1"})
	// entry 0 starts at 0x100: the first 256 bytes (head) go to bank 0 offset 0.
	// maincpu is absent, so it has the start of audiocpu, which wins
	rom := regions_rom([]int{1, 1, 2, 3, 0xb})
	if e := extract_mapped(cfg, hinfo, rom); e != nil {
		t.Fatal(e)
	}
	b0, b1 := read_bank(t, 0), read_bank(t, 1)
	if len(b0) != 16<<20 {
		t.Fatalf("large bank is %d bytes", len(b0))
	}
	for k := range 0x100 {
		if at(b0, k) != rom[8+k] {
			t.Fatalf("head byte %X", k)
		}
		if at(b0, 0x200+k) != rom[8+0x100+k] {
			t.Fatalf("audiocpu byte %X", k)
		}
		if at(b1, k) != rom[8+0x200+k] {
			t.Fatalf("oki byte %X", k)
		}
	}
	for k := 0x100; k < 0x200; k++ {
		if b0[k] != 0 {
			t.Fatalf("bank 0 gap at %X", k)
		}
	}
	// a start of FFFF is an ordinary start: it lies beyond this ROM, so gfx takes the rest
	rom = regions_rom([]int{0, 1, 2, 3, 0xffff})
	if e := extract_mapped(cfg, hinfo, rom); e != nil {
		t.Fatal(e)
	}
	if at(read_bank(t, 3), 0x200) != rom[8+0x300+0x600] {
		t.Fatal("gfx must extend over the firmware bytes")
	}
	if fw, _ := os.ReadFile("firmware"); len(fw) != 0 {
		t.Fatal("no byte reaches the firmware entry")
	}
}

// header table in big-endian order (reverse=false)
func Test_extract_mapped_not_reversed(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, nil)
	hinfo.Reverse = false
	rom := regions_rom([]int{0, 1, 2, 3, 0xb})
	for k := range regions_list {
		rom[2*k], rom[2*k+1] = rom[2*k+1], rom[2*k]
	}
	if e := extract_mapped(cfg, hinfo, rom); e != nil {
		t.Fatal(e)
	}
	if at(read_bank(t, 1), 5) != rom[8+0x205] {
		t.Fatal("oki byte 5")
	}
	fw, e := os.ReadFile("firmware")
	if e != nil {
		t.Fatal(e)
	}
	if !bytes.Equal(fw, rom[8+0xb00:]) {
		t.Fatal("firmware content")
	}
}

// the offset parameter is cut to the bank address width, as in the HDL
func Test_extract_mapped_offset_truncation(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, nil)
	cfg.Params[0].Value = "24'hc0_0100" // bit 22 and 23 are outside an 8 MB bank (22 bits of words)
	rom := regions_rom([]int{0, 1, 2, 3, 0xb})
	if e := extract_mapped(cfg, hinfo, rom); e != nil {
		t.Fatal(e)
	}
	if at(read_bank(t, 0), 0x200+7) != rom[8+0x107] {
		t.Fatal("audiocpu byte 7 must be at 0x207")
	}
}

// the HDL reads the table at byte 0
func Test_extract_mapped_rejects_offset_start(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, nil)
	hinfo.Start = 2
	if e := extract_mapped(cfg, hinfo, regions_rom([]int{0, 1, 2, 3, 0xb})); e == nil {
		t.Error("a table that does not start at byte 0 must fail")
	}
}

func Test_extract_mapped_rejects_bad_setups(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, nil)
	if e := extract_mapped(cfg, hinfo, regions_rom([]int{0, 1, 2, 3, 0xb})[:3]); e == nil {
		t.Error("a ROM without the whole header table must fail")
	}
	// graphics are not placed above the bank size
	cfg.Region_map.Entries[3].Ilv = 0
	rom := regions_rom([]int{0, 1, 2, 3, 0xb})
	rom = append(rom, make([]byte, 16<<20)...)
	rom[2*4], rom[2*4+1] = 0xff, 0xff // firmware at FFFF00: the gfx entry, in bank 2 only, takes 16 MB
	if e := extract_mapped(cfg, hinfo, rom); e == nil {
		t.Error("data beyond the bank size must fail")
	}
}

func Test_extract_mapped_honors_noswab(t *testing.T) {
	t.Chdir(t.TempDir())
	cfg, hinfo := regions_setup(t, nil)
	cfg.Download.Noswab = true
	rom := regions_rom([]int{0, 1, 2, 3, 0xb})
	if e := extract_mapped(cfg, hinfo, rom); e != nil {
		t.Fatal(e)
	}
	if b0 := read_bank(t, 0); b0[5] != rom[8+5] {
		t.Fatal("noswab must keep the byte order")
	}
}
