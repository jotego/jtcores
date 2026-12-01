package sdram

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"jotego/jtframe/macros"
	"jotego/jtframe/mem"
	"jotego/jtframe/mra"
)

func TestSwapBytes(t *testing.T) {
	rom := []byte{0, 1, 2, 3, 4, 5}
	swapBytes(rom, 0)
	want := []byte{1, 0, 3, 2, 5, 4}
	if !bytes.Equal(rom, want) {
		t.Fatalf("swapBytes start 0 mismatch: got=%v want=%v", rom, want)
	}

	rom = []byte{0, 1, 2, 3, 4, 5}
	swapBytes(rom, 2)
	want = []byte{0, 1, 3, 2, 5, 4}
	if !bytes.Equal(rom, want) {
		t.Fatalf("swapBytes start 2 mismatch: got=%v want=%v", rom, want)
	}
}

func TestDeriveGameFromWD(t *testing.T) {
	wd := t.TempDir()
	gameDir := filepath.Join(wd, "bublbobl")
	mustMkdirAll(t, gameDir)

	restore := chdir(t, gameDir)
	defer restore()

	got, err := deriveGameFromWD()
	if err != nil {
		t.Fatalf("deriveGameFromWD returned error: %v", err)
	}
	if got != "bublbobl" {
		t.Fatalf("deriveGameFromWD mismatch: got=%q", got)
	}
}

func TestDeriveGameFromWDFailsForGenericFolder(t *testing.T) {
	wd := t.TempDir()
	gameDir := filepath.Join(wd, "game")
	mustMkdirAll(t, gameDir)

	restore := chdir(t, gameDir)
	defer restore()

	_, err := deriveGameFromWD()
	if err == nil {
		t.Fatalf("deriveGameFromWD should fail for folder named game")
	}
	if !strings.Contains(err.Error(), "jtutil sdram <game>") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestValidateWD(t *testing.T) {
	root := t.TempDir()
	good := filepath.Join(root, "core", "ver", "mygame")
	bad := filepath.Join(root, "core", "sim", "mygame")
	mustMkdirAll(t, good)
	mustMkdirAll(t, bad)

	restore := chdir(t, good)
	defer restore()

	if err := validateWD(); err != nil {
		t.Fatalf("validateWD should pass in ver/game folder: %v", err)
	}

	restore2 := chdir(t, bad)
	defer restore2()

	err := validateWD()
	if err == nil {
		t.Fatalf("validateWD should fail outside ver/game")
	}
	if !strings.Contains(err.Error(), "ver/game") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestDeriveCoreFromWD(t *testing.T) {
	jtroot := t.TempDir()
	t.Setenv("JTROOT", jtroot)
	mustMkdirAll(t, filepath.Join(jtroot, "cores", "contra"))

	root := t.TempDir()
	wd := filepath.Join(root, "contra", "ver", "g1")
	mustMkdirAll(t, wd)

	restore := chdir(t, wd)
	defer restore()

	got, err := deriveCoreFromWD()
	if err != nil {
		t.Fatalf("deriveCoreFromWD returned error: %v", err)
	}
	if got != "contra" {
		t.Fatalf("deriveCoreFromWD mismatch: got=%q want=%q", got, "contra")
	}
}

func TestDeriveCoreFromWDFailsWhenCoreFolderMissing(t *testing.T) {
	jtroot := t.TempDir()
	t.Setenv("JTROOT", jtroot)
	mustMkdirAll(t, filepath.Join(jtroot, "cores"))

	root := t.TempDir()
	wd := filepath.Join(root, "missingcore", "ver", "g1")
	mustMkdirAll(t, wd)

	restore := chdir(t, wd)
	defer restore()

	_, err := deriveCoreFromWD()
	if err == nil {
		t.Fatalf("deriveCoreFromWD should fail when core folder does not exist")
	}
	if !strings.Contains(err.Error(), "core folder not found") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestDumpWritesAndPads(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	rom := []byte{0, 1, 2, 3, 4, 5, 6, 7}
	next, err := dump("sdram_bank0.bin", rom, 2, 6, len(rom), 8)
	if err != nil {
		t.Fatalf("dump returned error: %v", err)
	}
	if next != 6 {
		t.Fatalf("dump next mismatch: got=%d want=%d", next, 6)
	}

	got, err := os.ReadFile("sdram_bank0.bin")
	if err != nil {
		t.Fatalf("failed reading output file: %v", err)
	}
	want := []byte{2, 3, 4, 5, 0, 0, 0, 0}
	if !bytes.Equal(got, want) {
		t.Fatalf("dump output mismatch: got=%v want=%v", got, want)
	}
}

func TestDumpUsesLimitWhenEndIsZero(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	rom := []byte{10, 11, 12, 13, 14}
	next, err := dump("sdram_bank1.bin", rom, 1, 0, 4, 0)
	if err != nil {
		t.Fatalf("dump returned error: %v", err)
	}
	if next != 4 {
		t.Fatalf("dump next mismatch: got=%d want=%d", next, 4)
	}

	got, err := os.ReadFile("sdram_bank1.bin")
	if err != nil {
		t.Fatalf("failed reading output file: %v", err)
	}
	want := []byte{11, 12, 13}
	if !bytes.Equal(got, want) {
		t.Fatalf("dump output mismatch: got=%v want=%v", got, want)
	}
}

func TestDumpErrorsWhenBoundsAreInvalid(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	rom := []byte{0, 1, 2, 3}

	_, err := dump("bad.bin", rom, 3, 2, len(rom), 0)
	if err == nil {
		t.Fatalf("dump should fail when p1 < p0")
	}
	if !strings.Contains(err.Error(), "beyond end") {
		t.Fatalf("unexpected error: %v", err)
	}

	_, err = dump("bad2.bin", rom, 0, 10, len(rom), 0)
	if err == nil {
		t.Fatalf("dump should fail when p1 > len(rom)")
	}
	if !strings.Contains(err.Error(), "ROM file is too short") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestDumpRemovesEmptyRegionFile(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	rom := []byte{0, 1, 2, 3}
	if err := os.WriteFile("empty.bin", []byte{1, 2}, 0664); err != nil {
		t.Fatalf("setup failed: %v", err)
	}

	next, err := dump("empty.bin", rom, 2, 2, len(rom), 0)
	if err != nil {
		t.Fatalf("dump returned error: %v", err)
	}
	if next != 2 {
		t.Fatalf("dump next mismatch: got=%d want=%d", next, 2)
	}

	_, err = os.Stat("empty.bin")
	if !os.IsNotExist(err) {
		t.Fatalf("empty.bin should be removed, stat err=%v", err)
	}
}

func TestDumpAcceptsMissingEmptyRegionFile(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	rom := []byte{0, 1, 2, 3}
	var next int
	var err error
	output := captureStdout(t, func() {
		next, err = dump("empty.bin", rom, 2, 2, len(rom), 0)
	})
	if err != nil {
		t.Fatalf("dump returned error: %v", err)
	}
	if next != 2 {
		t.Fatalf("dump next mismatch: got=%d want=%d", next, 2)
	}
	if !strings.Contains(output, "Warning: empty region file does not exist empty.bin") {
		t.Fatalf("missing-file warning not reported: %q", output)
	}
}

func TestSdramBankSizeDefaultsTo8MB(t *testing.T) {
	macros.MakeFromMap(map[string]string{})
	got := sdramBankSize()
	want := 8 * 1024 * 1024
	if got != want {
		t.Fatalf("sdramBankSize default mismatch: got=%d want=%d", got, want)
	}
}

func TestSdramBankSizeUsesLargeMacroFallback(t *testing.T) {
	macros.MakeFromMap(map[string]string{
		"JTFRAME_SDRAM_LARGE": "1",
	})
	got := sdramBankSize()
	want := 16 * 1024 * 1024
	if got != want {
		t.Fatalf("sdramBankSize large mismatch: got=%d want=%d", got, want)
	}
}

func TestBankOffsetReadsReversedHeaderEntries(t *testing.T) {
	macros.MakeFromMap(map[string]string{
		"JTFRAME_HEADER": "16",
	})
	rom := make([]byte, 0x250010)
	copy(rom, []byte{
		0x00, 0x00,
		0x40, 0x00, // 0x0040 << 12 = 0x40000
		0x50, 0x01, // 0x0150 << 12 = 0x150000
		0x50, 0x02, // 0x0250 << 12 = 0x250000
	})
	hinfo := mra.HeaderOffset{
		Bits:    12,
		Reverse: true,
		Start:   0,
		Regions: []string{"maincpu", "audiocpu", "k052109", "obj"},
	}

	offsets, regions, err := bankOffset(len(hinfo.Regions), hinfo, rom)
	if err != nil {
		t.Fatalf("bankOffset returned error: %v", err)
	}
	if len(regions) != len(hinfo.Regions) {
		t.Fatalf("region count mismatch: got=%d want=%d", len(regions), len(hinfo.Regions))
	}
	if got, want := offsets[1], 0x40000+16; got != want {
		t.Fatalf("bank 1 offset mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := offsets[2], 0x150000+16; got != want {
		t.Fatalf("bank 2 offset mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := offsets[3], 0x250000+16; got != want {
		t.Fatalf("bank 3 offset mismatch: got=%#x want=%#x", got, want)
	}
}

func TestBankOffsetSkipsHeaderEntryZeroForBankLUT(t *testing.T) {
	macros.MakeFromMap(map[string]string{
		"JTFRAME_HEADER": "32",
	})
	rom := make([]byte, 0x2C80020)
	copy(rom, []byte{
		0x00, 0x08, // dummy/base: 0x0008 << 16 = 0x0080000
		0x00, 0x88, // BA1:        0x0088 << 16 = 0x0880000
		0x01, 0x88, // BA2:        0x0188 << 16 = 0x1880000
		0x02, 0x88, // BA3:        0x0288 << 16 = 0x2880000
		0x02, 0xC8, // end:        0x02C8 << 16 = 0x2C80000
		0x02, 0xC8, // future expansion entry; ignored by bank split
	})
	hinfo := mra.HeaderOffset{
		Bits:    16,
		Reverse: false,
		Start:   0,
		Regions: []string{"simm1.0", "simm3.0", "simm4.0", "simm5.0", "simm2.0", "simm6.0"},
	}

	offsets, _, err := bankOffset(len(hinfo.Regions), hinfo, rom)
	if err != nil {
		t.Fatalf("bankOffset returned error: %v", err)
	}
	if got, want := offsets[1], 0x0880000+32; got != want {
		t.Fatalf("bank 1 offset mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := offsets[2], 0x1880000+32; got != want {
		t.Fatalf("bank 2 offset mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := offsets[3], 0x2880000+32; got != want {
		t.Fatalf("bank 3 offset mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := offsets[4], len(rom); got != want {
		t.Fatalf("end offset mismatch: got=%#x want=%#x", got, want)
	}
}

func TestBankEndOffsetEndsLastDeclaredBankAtProm(t *testing.T) {
	offsets := []int{0, 0x30004, 0x38004, 0x90004, 0xc0004}
	if got, want := bankEndOffset(0, 3, offsets, offsets[4]), offsets[1]; got != want {
		t.Fatalf("bank 0 end mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := bankEndOffset(1, 3, offsets, offsets[4]), offsets[2]; got != want {
		t.Fatalf("bank 1 end mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := bankEndOffset(2, 3, offsets, offsets[4]), offsets[4]; got != want {
		t.Fatalf("last declared bank end mismatch: got=%#x want=%#x", got, want)
	}
}

func TestBankEndOffsetUsesPromForSingleBankCore(t *testing.T) {
	offsets := []int{0, 0x200000, 0x200000, 0x200000, 0x128000}
	if got, want := bankEndOffset(0, 1, offsets, offsets[4]), offsets[4]; got != want {
		t.Fatalf("single bank end mismatch: got=%#x want=%#x", got, want)
	}
}

func TestBankEndOffsetCapsNextBankAtProm(t *testing.T) {
	offsets := []int{0, 0x40008, 0x340008, 0x3e0008, 0x3d0008}
	if got, want := bankEndOffset(2, 4, offsets, offsets[4]), offsets[4]; got != want {
		t.Fatalf("bank before PROM end mismatch: got=%#x want=%#x", got, want)
	}
	if got, want := bankEndOffset(3, 4, offsets, offsets[4]), offsets[4]; got != want {
		t.Fatalf("blank bank after PROM end mismatch: got=%#x want=%#x", got, want)
	}
}

func TestPromEndOffsetClampsPastROMEnd(t *testing.T) {
	const romLen = 0x210008
	got := 0
	output := captureStdout(t, func() {
		got = promEndOffset([]int{0, 0x80008, 0x110008, 0x190008, 0x280008}, 4, romLen)
	})
	if got != romLen {
		t.Fatalf("PROM end mismatch: got=%#x want=%#x", got, romLen)
	}
	if !strings.Contains(output, "WARNING: JTFRAME_PROM_START ($280008) is beyond ROM end ($210008)") {
		t.Fatalf("expected PROM warning, got %q", output)
	}
}

func TestPromEndOffsetUsesInRangePROM(t *testing.T) {
	const promStart = 0x280008
	output := captureStdout(t, func() {
		if got := promEndOffset([]int{0, 0x80008, 0x110008, 0x190008, promStart}, 4, 0x283008); got != promStart {
			t.Fatalf("PROM end mismatch: got=%#x want=%#x", got, promStart)
		}
	})
	if output != "" {
		t.Fatalf("unexpected PROM warning: %q", output)
	}
}

func TestSdramDumpBankCountUsesDeclaredBanks(t *testing.T) {
	cfg := &mem.MemConfig{}
	cfg.SDRAM.Banks = make([]mem.SDRAMBank, 3)
	if got, want := sdramDumpBankCount(cfg, []int{0, 1, 2, 3, 4, 5}, 8, 8), 3; got != want {
		t.Fatalf("declared bank count mismatch: got=%d want=%d", got, want)
	}
}

func TestSdramDumpBankCountUsesHeaderOffsetsForCacheLanes(t *testing.T) {
	cfg := &mem.MemConfig{}
	cfg.SDRAM.Cache_lanes = []mem.SDRAMCacheLine{{
		Name: "simm2",
		At:   mem.SDRAMCacheAddr{Defined: true, Bank: 0, Chip: 1},
	}}
	if got, want := sdramDumpBankCount(cfg, []int{0, 1, 2, 3, 4, 5}, 8, 8), 6; got != want {
		t.Fatalf("cache-lane header-offset bank count mismatch: got=%d want=%d", got, want)
	}
}

func TestSdramDumpBankCountUsesFullRangeForCacheLanes(t *testing.T) {
	cfg := &mem.MemConfig{}
	cfg.SDRAM.Cache_lanes = []mem.SDRAMCacheLine{{Name: "gfxdma"}}
	if got, want := sdramDumpBankCount(cfg, []int{0, 1, 2, 3, 4, 5}, 8, 8), 8; got != want {
		t.Fatalf("full-range cache-lane bank count mismatch: got=%d want=%d", got, want)
	}
}

func TestRemapAddressBitsHvvvx(t *testing.T) {
	macros.MakeFromMap(map[string]string{"JTFRAME_HEADER": "0"})
	gfx, err := parseGfxPattern("hvvvx")
	if err != nil {
		t.Fatalf("parseGfxPattern returned error: %v", err)
	}
	got := make([]int, 16)
	for k := range got {
		got[k] = remapAddressBits(k, gfx)
	}
	want := []int{0, 1, 4, 5, 8, 9, 12, 13, 16, 17, 20, 21, 24, 25, 28, 29}
	if !bytes.Equal(intsToBytes(got), intsToBytes(want)) {
		t.Fatalf("hvvvx mapping mismatch: got=%v want=%v", got, want)
	}
}

func TestApplyGfxSortRangeHvvvx(t *testing.T) {
	macros.MakeFromMap(map[string]string{"JTFRAME_HEADER": "0"})
	rom := make([]byte, 32)
	for k := range rom {
		rom[k] = byte(k)
	}
	err := applyGfxSortRange(rom, 0, len(rom), "hvvvx")
	if err != nil {
		t.Fatalf("applyGfxSortRange returned error: %v", err)
	}
	gfx, err := parseGfxPattern("hvvvx")
	if err != nil {
		t.Fatalf("parseGfxPattern returned error: %v", err)
	}
	for src := 0; src < len(rom); src++ {
		dst := remapAddressBits(src, gfx)
		if rom[dst] != byte(src) {
			t.Fatalf("wrong byte at dst=%d: got=%d want=%d", dst, rom[dst], src)
		}
	}
}

func TestApplyGfxSortRangeHvvvv(t *testing.T) {
	macros.MakeFromMap(map[string]string{"JTFRAME_HEADER": "0"})
	rom := make([]byte, 32)
	for k := range rom {
		rom[k] = byte(k)
	}
	err := applyGfxSortRange(rom, 0, len(rom), "hvvvv")
	if err != nil {
		t.Fatalf("applyGfxSortRange returned error: %v", err)
	}
	gfx, err := parseGfxPattern("hvvvv")
	if err != nil {
		t.Fatalf("parseGfxPattern returned error: %v", err)
	}
	for src := 0; src < len(rom); src++ {
		dst := remapAddressBits(src, gfx)
		if rom[dst] != byte(src) {
			t.Fatalf("wrong byte at dst=%d: got=%d want=%d", dst, rom[dst], src)
		}
	}
}

func TestShouldApplyGfxEn(t *testing.T) {
	if !shouldApplyGfxEn("not_higemaru", "1942", nil, nil) {
		t.Fatalf("not_higemaru should apply for game 1942")
	}
	if shouldApplyGfxEn("not_higemaru", "higemaru", nil, nil) {
		t.Fatalf("not_higemaru should not apply for game higemaru")
	}
	if shouldApplyGfxEn("metrocrs", "rthunder", nil, nil) {
		t.Fatalf("metrocrs should not apply for game rthunder")
	}
	if !shouldApplyGfxEn("metrocrs", "metrocrs", nil, nil) {
		t.Fatalf("metrocrs should apply for game metrocrs")
	}
}

func TestShouldApplyGfxEnUsesHeaderRegister(t *testing.T) {
	regs := []mra.HeaderReg{{Name: "metrocrs", Pos: "2[3]"}}
	rom := []byte{0, 0, 0x08}
	if !shouldApplyGfxEn("metrocrs", "aliensec", rom, regs) {
		t.Fatalf("metrocrs header bit should apply for aliensec")
	}
	rom[2] = 0
	if shouldApplyGfxEn("metrocrs", "metrocrs", rom, regs) {
		t.Fatalf("cleared metrocrs header bit should override setname fallback")
	}
}

func TestReadHeaderRegisterMultiPart(t *testing.T) {
	rom := []byte{0, 0, 0x80, 0x34}
	got, err := readHeaderRegister("2[7],3[7:0]", rom)
	if err != nil {
		t.Fatalf("readHeaderRegister returned error: %v", err)
	}
	if want := 0x134; got != want {
		t.Fatalf("header register value mismatch: got=%#x want=%#x", got, want)
	}
}

func TestCollectSimFiles(t *testing.T) {
	cfg := &mem.MemConfig{
		Params: []mem.Param{{Name: "TILES", Value: "22'h100"}},
		SDRAM: mem.SDRAMCfg{
			Banks: []mem.SDRAMBank{{
				Buses: []mem.SDRAMBus{{
					Name:       "tiles",
					Offset:     "TILES",
					Addr_width: 4,
					Data_width: 16,
					Simfile:    mem.SDRAMBusSimfile{Name: "tiles.bin", Big_endian: true},
				}},
			}},
			Cache_lanes: []mem.SDRAMCacheLine{{
				Name:       "line",
				Data_width: 32,
				Blocks:     mem.SDRAMCacheCfg{Count: 1, Size: "64B"},
				At:         mem.SDRAMCacheAddr{Bank: 3, Offset: "0x20", Length: "64B"},
				Simfile:    mem.SDRAMCacheSimfile{Name: "line.bin", Big_endian: true},
			}},
		},
	}
	all, err := collectSimFiles(cfg)
	if err != nil {
		t.Fatalf("collectSimFiles returned error: %v", err)
	}
	if len(all) != 2 {
		t.Fatalf("collectSimFiles length mismatch: got=%d want=2", len(all))
	}
	if all[0].offset != 0x200 || all[0].length != 16 || !all[0].big_endian {
		t.Fatalf("unexpected bus sim entry: %+v", all[0])
	}
	if all[1].bank != 3 || all[1].offset != 0x40 || all[1].length != 64 || !all[1].big_endian {
		t.Fatalf("unexpected cache-lane sim entry: %+v", all[1])
	}
}

func TestCollectSimFilesRejects8BitBigEndian(t *testing.T) {
	cfg := &mem.MemConfig{
		SDRAM: mem.SDRAMCfg{
			Banks: []mem.SDRAMBank{{
				Buses: []mem.SDRAMBus{{
					Name:       "tiles",
					Addr_width: 4,
					Data_width: 8,
					Simfile:    mem.SDRAMBusSimfile{Name: "tiles.bin", Big_endian: true},
				}},
			}},
		},
	}
	_, err := collectSimFiles(cfg)
	if err == nil {
		t.Fatalf("collectSimFiles should reject 8-bit big-endian simfiles")
	}
}

func TestCollectSimFilesUsesExplicitWideCacheLaneSimDataType(t *testing.T) {
	cfg := &mem.MemConfig{
		SDRAM: mem.SDRAMCfg{
			Cache_lanes: []mem.SDRAMCacheLine{{
				Name:       "tiles",
				Data_width: 128,
				Blocks:     mem.SDRAMCacheCfg{Count: 1, Size: "64B"},
				At:         mem.SDRAMCacheAddr{Bank: 3, Offset: "0x20", Length: "64B"},
				Simfile:    mem.SDRAMCacheSimfile{Name: "tiles.bin", Big_endian: true, Data_type: "u32"},
			}},
		},
	}
	all, err := collectSimFiles(cfg)
	if err != nil {
		t.Fatalf("collectSimFiles returned error: %v", err)
	}
	if len(all) != 1 {
		t.Fatalf("collectSimFiles length mismatch: got=%d want=1", len(all))
	}
	if all[0].data_width != 32 {
		t.Fatalf("wrong resolved simfile data width: got=%d want=32", all[0].data_width)
	}
}

func TestCollectSimFilesRejectsWideBigEndianWithoutDataType(t *testing.T) {
	cfg := &mem.MemConfig{
		SDRAM: mem.SDRAMCfg{
			Cache_lanes: []mem.SDRAMCacheLine{{
				Name:       "tiles",
				Data_width: 128,
				Blocks:     mem.SDRAMCacheCfg{Count: 1, Size: "64B"},
				At:         mem.SDRAMCacheAddr{Bank: 3, Offset: "0x20", Length: "64B"},
				Simfile:    mem.SDRAMCacheSimfile{Name: "tiles.bin", Big_endian: true},
			}},
		},
	}
	_, err := collectSimFiles(cfg)
	if err == nil {
		t.Fatalf("collectSimFiles should reject wide big-endian simfiles without data_type")
	}
	if !strings.Contains(err.Error(), "simfile.data_type") {
		t.Fatalf("wrong error for missing data_type: %v", err)
	}
}

func TestApplySimFileCreatesAndPatchesBank(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	if err := os.WriteFile("tiles.bin", []byte{0, 1, 2, 3}, 0664); err != nil {
		t.Fatalf("setup failed: %v", err)
	}
	entry := sim_file_entry{
		kind:       "bus",
		name:       "tiles",
		path:       "tiles.bin",
		bank:       2,
		offset:     2,
		length:     4,
		data_width: 16,
		big_endian: true,
	}
	if err := applySimFile(entry); err != nil {
		t.Fatalf("applySimFile returned error: %v", err)
	}
	got, err := os.ReadFile("sdram_bank2.bin")
	if err != nil {
		t.Fatalf("failed reading output bank: %v", err)
	}
	if len(got) != sdramBankSize() {
		t.Fatalf("bank size mismatch: got=%d want=%d", len(got), sdramBankSize())
	}
	want := []byte{0, 0, 1, 0, 3, 2}
	if !bytes.Equal(got[:6], want) {
		t.Fatalf("patched bank mismatch: got=%v want=%v", got[:6], want)
	}
}

func TestApplySimFileRejectsWrongSize(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	if err := os.WriteFile("tiles.bin", []byte{0, 1, 2}, 0664); err != nil {
		t.Fatalf("setup failed: %v", err)
	}
	entry := sim_file_entry{
		kind:       "bus",
		name:       "tiles",
		path:       "tiles.bin",
		bank:       0,
		offset:     0,
		length:     4,
		data_width: 16,
	}
	err := applySimFile(entry)
	if err == nil {
		t.Fatalf("applySimFile should reject wrong-sized simfiles")
	}
	if !strings.Contains(err.Error(), "must be 4 bytes") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestSdramBankNameUsesSecondChipPrefix(t *testing.T) {
	cases := map[int]string{
		0: "sdram_bank0.bin",
		3: "sdram_bank3.bin",
		4: "sdram2_bank0.bin",
		7: "sdram2_bank3.bin",
	}
	for bank, want := range cases {
		if got := sdramBankName(bank); got != want {
			t.Fatalf("wrong bank name for %d: got=%q want=%q", bank, got, want)
		}
	}
}

func TestValidateSimBoundsRejectsSecondChipWithoutXL(t *testing.T) {
	macros.MakeFromMap(nil)
	err := validateSimBoundsChip(0, 1, 0, 1024, "cache-lane", "tiles")
	if err == nil {
		t.Fatal("Expected second SDRAM chip to require JTFRAME_SDRAM_XL")
	}
	if !strings.Contains(err.Error(), "JTFRAME_SDRAM_XL") {
		t.Fatalf("unexpected error: %v", err)
	}
}

func TestValidateSimBoundsAcceptsSecondChipWithXL(t *testing.T) {
	macros.MakeFromMap(map[string]string{"JTFRAME_SDRAM_XL": ""})
	if err := validateSimBoundsChip(3, 1, 0, 16*1024*1024, "cache-lane", "tiles"); err != nil {
		t.Fatal(err)
	}
}

func TestMakeSymlinkLinksNvramToRestoreBramNames(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()

	jtroot := filepath.Join(dir, "jtroot")
	mustMkdirAll(t, filepath.Join(jtroot, "rom"))
	t.Setenv("JTROOT", jtroot)
	if err := os.WriteFile(filepath.Join(jtroot, "rom", "JOJON.RAM"), []byte{1, 2, 3, 4}, 0664); err != nil {
		t.Fatalf("setup failed: %v", err)
	}

	cfg := &mem.MemConfig{
		BRAM: []mem.BRAMBus{
			{Name: "eeprom", Ioctl: mem.BRAMBus_Ioctl{Restore: true}},
			{Name: "shadow", Ioctl: mem.BRAMBus_Ioctl{Save: true}},
		},
	}
	if err := makeSymlink(cfg, "jojon"); err != nil {
		t.Fatalf("makeSymlink returned error: %v", err)
	}

	wantRam := filepath.Join(jtroot, "rom", "JOJON.RAM")
	if got, err := os.Readlink("nvram.bin"); err != nil || got != wantRam {
		t.Fatalf("nvram.bin link mismatch: got=%q err=%v", got, err)
	}
	if got, err := os.Readlink("eeprom.bin"); err != nil || got != wantRam {
		t.Fatalf("eeprom.bin link mismatch: got=%q err=%v", got, err)
	}
	if _, err := os.Lstat("shadow.bin"); !os.IsNotExist(err) {
		t.Fatalf("save-only BRAM should not be linked, stat err=%v", err)
	}
	wantRom := filepath.Join(jtroot, "rom", "jojon.rom")
	if got, err := os.Readlink("rom.bin"); err != nil || got != wantRom {
		t.Fatalf("rom.bin link mismatch: got=%q err=%v", got, err)
	}
}

func captureStdout(t *testing.T, fn func()) string {
	t.Helper()
	old := os.Stdout
	r, w, err := os.Pipe()
	if err != nil {
		t.Fatalf("pipe failed: %v", err)
	}
	os.Stdout = w
	fn()
	os.Stdout = old
	if err := w.Close(); err != nil {
		t.Fatalf("close stdout pipe failed: %v", err)
	}
	var buf bytes.Buffer
	if _, err := buf.ReadFrom(r); err != nil {
		t.Fatalf("read stdout pipe failed: %v", err)
	}
	if err := r.Close(); err != nil {
		t.Fatalf("close read pipe failed: %v", err)
	}
	return buf.String()
}

func intsToBytes(ref []int) []byte {
	aux := make([]byte, len(ref))
	for k := range ref {
		aux[k] = byte(ref[k])
	}
	return aux
}

func mustMkdirAll(t *testing.T, path string) {
	t.Helper()
	if err := os.MkdirAll(path, 0775); err != nil {
		t.Fatalf("mkdir failed for %s: %v", path, err)
	}
}

func chdir(t *testing.T, dir string) func() {
	t.Helper()
	old, err := os.Getwd()
	if err != nil {
		t.Fatalf("getwd failed: %v", err)
	}
	if err = os.Chdir(dir); err != nil {
		t.Fatalf("chdir to %s failed: %v", dir, err)
	}
	return func() {
		if e := os.Chdir(old); e != nil {
			t.Fatalf("restore chdir failed: %v", e)
		}
	}
}

func TestDumpBRAMROMsSplitsBanksAndBytes(t *testing.T) {
	dir := t.TempDir()
	restore := chdir(t, dir)
	defer restore()
	macros.MakeFromMap(map[string]string{
		"JTFRAME_HEADER":    "2",
		"JTFRAME_BA3_START": "0x10",
	})
	rom := make([]byte, 0x30)
	for k := range rom {
		rom[k] = byte(k)
	}
	cfg := &mem.MemConfig{
		Params: []mem.Param{{Name: "BIG", Value: "(3<<22)+((20-`JTFRAME_BA3_START)>>1)"}},
	}
	cfg.BRAM = make([]mem.BRAMBus, 2)
	cfg.BRAM[0].Name, cfg.BRAM[0].Addr_width, cfg.BRAM[0].Data_width = "big", 2, 16
	cfg.BRAM[0].ROM.Offset = "BIG"
	cfg.BRAM[1].Name, cfg.BRAM[1].Addr_width, cfg.BRAM[1].Data_width = "low", 3, 8
	cfg.BRAM[1].ROM.Offset = "1"
	offsets := []int{0, 0x30, 0x30, 0x12, 0x30}
	if err := dumpBRAMROMs(cfg, rom, offsets); err != nil {
		t.Fatalf("dumpBRAMROMs returned error: %v", err)
	}
	for name, want := range map[string][]byte{
		"big_lo.bin": {0x16, 0x18},
		"big_hi.bin": {0x17, 0x19},
		"low.bin":    {4, 5, 6, 7, 8, 9, 10, 11},
	} {
		got, err := os.ReadFile(name)
		if err != nil {
			t.Fatalf("failed reading %s: %v", name, err)
		}
		if !bytes.Equal(got, want) {
			t.Fatalf("%s mismatch: got=%v want=%v", name, got, want)
		}
	}
}
