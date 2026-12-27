/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"bytes"
	"crypto/sha256"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"jotego/jtframe/xmlnode"
)

func TestPatchVariantLoadsProgramAfterNvram(t *testing.T) {
	make_stock := func() *xmlnode.XMLNode {
		root := xmlnode.MakeNode("misterromdescription")
		root.AddNode("rbf", "stock")
		rom := root.AddNode("rom").AddAttr("index", "0")
		rom.AddNode("patch", "CA FE").AddAttr("offset", "0x40")
		root.AddNode("rom").AddAttr("index", "2").AddNode("part", "01 02 03 04")
		root.AddNode("nvram").AddAttr("index", "2").AddAttr("size", "4")
		return &root
	}
	root, variant := make_stock(), make_stock()
	source := patchSource{Altversion: "Scores", Mister_only: true, NvramSize: 8}
	if err := source.validate_variant(variant); err != nil {
		t.Fatal(err)
	}
	source.configure_variant(variant, rom_by_index(variant, "0"))
	if got := variant.Child("rbf").GetText(); got != "stock" {
		t.Errorf("variant RBF %q, want stock", got)
	}
	if variant.MatchChild(func(node *xmlnode.XMLNode) bool { return node.GetName() == "misteronly" }) == nil {
		t.Fatal("MiSTer-only variant should carry its target marker")
	}
	if got := variant.Child("nvram").GetAttr("size"); got != "8" {
		t.Errorf("variant NVRAM size %q, want 8", got)
	}
	defaults := rawdata2bytes(rom_by_index(variant, "2").Child("part").GetText())
	if !bytes.Equal(defaults, []byte{1, 2, 3, 4, 0, 0, 0, 0}) {
		t.Errorf("variant defaults %x", defaults)
	}
	children := variant.GetChildren()
	if children[len(children)-1].GetAttr("index") != "0" {
		t.Fatal("program ROM does not follow NVRAM")
	}
	if root.Child("rbf").GetText() != "stock" || root.Child("nvram").GetAttr("size") != "4" {
		t.Fatal("variant changed the stock MRA")
	}
}

func TestInvalidPatchAssetsDoNotBlockStockMRAs(t *testing.T) {
	root := t.TempDir()
	init_test_git(t, root)
	t.Setenv("JTROOT", root)
	t.Setenv("CORES", filepath.Join(root, "cores"))
	t.Setenv("JTFRAME", filepath.Join(root, "modules", "jtframe"))
	write := func(name string, data []byte) {
		t.Helper()
		path := filepath.Join(root, name)
		if err := os.MkdirAll(filepath.Dir(path), 0755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, data, 0644); err != nil {
			t.Fatal(err)
		}
	}
	write("cores/audit/cfg/macros.def", []byte(`CORENAME=JTAUDIT
JTFRAME_HEADER=64
JTFRAME_WIDTH=320
JTFRAME_HEIGHT=240
JTFRAME_LF_HW=9
JTFRAME_LF_VW=8
`))
	write("cores/audit/cfg/mame2mra.toml", []byte(`
[parse]
sourcefile=["audit.cpp"]
[header]
embed=["key"]
offset={regions=["scorecode"], optional=["scorecode"]}
[ROM]
order=["maincpu","scorecode"]
regions=[{name="scorecode", len=4}]
patches=[{setname="stale", altversion="Scores", offset=4, data="AA"}]
[[ROM.patch_sources]]
format="cps2"
patches="patches"
binaries="binaries"
region="scorecode"
altversion="Scores"
`))
	names := []string{"stale", "missing", "oversized", "healthy"}
	const sha1 = "9ac2035b6be3d844dfce0f10e7528a4c9474b5c9"
	var xml strings.Builder
	xml.WriteString("<mame>")
	for _, name := range names {
		fmt.Fprintf(&xml, `
<machine name="%s" sourcefile="audit.cpp">
  <description>%s</description>
  <rom name="key.bin" size="20" region="key" offset="0" crc="12345678" sha1="%s"/>
  <rom name="code.bin" size="16" region="maincpu" offset="0" crc="aabbccdd" sha1="%s"/>
  <display width="320" height="240" rotate="0"/>
</machine>
`, name, name, sha1, sha1)
	}
	xml.WriteString("</mame>")
	write("doc/mame.xml", []byte(xml.String()))
	code := []byte{0x4e, 0x75}
	fingerprint := fmt.Sprintf("%x", sha256.Sum256([]byte(fmt.Sprintf("key %s\n000000 000010 %s\n", sha1, sha1))))
	manifest_path := func(name string) string {
		return filepath.Join(root, "cores/audit/cfg/patches", name+".toml")
	}
	write_manifest := func(name, digest string, binary []byte) {
		t.Helper()
		patches := []ROMPatch{{Setname: name, Altversion: "Scores", Offset: 2, Data: "BA DC"}}
		if err := write_patch_toml(manifest_path(name), patches, digest, binary); err != nil {
			t.Fatal(err)
		}
	}
	for _, name := range names {
		write("cores/audit/cfg/binaries/"+name+".bin", code)
		write_manifest(name, fingerprint, code)
	}

	args := Args{Core: "audit", SkipROM: true, SkipPocket: true, Xml_path: filepath.Join(root, "doc/mame.xml")}
	if err := args.Convert(); err != nil {
		t.Fatal(err)
	}
	output := filepath.Join(root, "release/mra")
	stale_files := []string{
		"_alternatives/_stale/stale (Scores).mra",
		"_alternatives/_previous_title/older title (15kHz) (Scores).mra",
	}
	saved, err := os.ReadFile(filepath.Join(output, stale_files[0]))
	if err != nil {
		t.Fatal(err)
	}
	write("release/mra/"+stale_files[1], saved)
	other := bytes.Replace(saved, []byte("<rbf>jtaudit</rbf>"), []byte("<rbf>jtother</rbf>"), 1)
	if bytes.Equal(other, saved) {
		t.Fatal("could not create fixture for another core")
	}
	write("release/mra/other.mra", other)
	write("release/mra/README.txt", []byte("unrelated file"))

	write_manifest("stale", "stale-fingerprint", code)
	oversized := []byte{0x4e, 0x71, 0x4e, 0x71, 0x4e, 0x75}
	write("cores/audit/cfg/binaries/oversized.bin", oversized)
	write_manifest("oversized", fingerprint, oversized)
	if err := os.Remove(filepath.Join(root, "cores/audit/cfg/binaries/missing.bin")); err != nil {
		t.Fatal(err)
	}
	args.Setname = "stale"
	if err := args.Convert(); err == nil || !strings.Contains(err.Error(), `stale "Scores" skipped`) || strings.Contains(err.Error(), "missing") {
		t.Fatalf("single-set conversion: %v", err)
	}
	for _, stale := range stale_files {
		if _, err := os.Stat(filepath.Join(output, stale)); !os.IsNotExist(err) {
			t.Fatalf("stale alternative still in release: %s (%v)", stale, err)
		}
	}
	if _, err := os.Stat(filepath.Join(output, "_alternatives/_missing/missing (Scores).mra")); err != nil {
		t.Fatalf("single-set conversion touched an unrelated alternative: %v", err)
	}

	args.Setname = ""
	err = args.Convert()
	for _, want := range []string{`stale "Scores" skipped`, "fingerprint has changed", `missing "Scores" skipped`, "missing.bin", "oversized (Scores):"} {
		if err == nil || !strings.Contains(err.Error(), want) {
			t.Fatalf("missing %q in %v", want, err)
		}
	}
	for _, name := range names {
		if _, err := os.Stat(filepath.Join(root, "release/mra", name+".mra")); err != nil {
			t.Fatalf("stock MRA for %s: %v", name, err)
		}
	}
	alts, err := filepath.Glob(filepath.Join(root, "release/mra/_alternatives/*/*.mra"))
	if err != nil || len(alts) != 1 || filepath.Base(alts[0]) != "healthy (Scores).mra" {
		t.Fatalf("expected only the valid score MRA, got %v (%v)", alts, err)
	}
	for path, want := range map[string][]byte{"other.mra": other, "README.txt": []byte("unrelated file")} {
		got, err := os.ReadFile(filepath.Join(output, path))
		if err != nil || !bytes.Equal(got, want) {
			t.Fatalf("unrelated file %s was changed: %v", path, err)
		}
	}
}

func TestGeneratedPatchTomlRoundTrip(t *testing.T) {
	path := t.TempDir() + "/test.toml"
	code := []byte{0x4e, 0x75}
	const fingerprint = "stock-layout"
	want := []ROMPatch{
		{Setname: "test", Altversion: "Scores", Offset: 2, Data: "BA DC FE DC"},
		{Setname: "test", Altversion: "Scores", Offset: 16, Data: strings.Repeat("AB CD ", 8) + "EF"},
	}
	if err := write_patch_toml(path, want, fingerprint, code); err != nil {
		t.Fatal(err)
	}
	text, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Count(string(text), "[[ROM.patches]]") != 1 || !bytes.Contains(text, []byte("hunks = [")) {
		t.Fatalf("patches should share one table:\n%s", text)
	}
	read := func(setname string, limit int) ([]ROMPatch, error) {
		return read_patch_toml(bytes.NewReader(text), setname, "Scores", limit, fingerprint, code)
	}
	got, err := read("test", 33)
	if err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("round-trip patches: %+v", got)
	}
	if _, err := read("other", 33); err == nil {
		t.Fatal("accepted a patch for the wrong set")
	}
	if _, err := read("test", 32); err == nil {
		t.Fatal("accepted a patch extending outside of the program")
	}
	if _, err := read_patch_toml(bytes.NewReader(text), "test", "Scores", 33, "different-layout", code); err == nil {
		t.Fatal("accepted a patch for the wrong ROM layout")
	}
	if _, err := read_patch_toml(bytes.NewReader(text), "test", "Scores", 33, fingerprint, []byte{0x4e, 0x71}); err == nil {
		t.Fatal("accepted a patch with a mismatched score PROM")
	}
	for _, invalid := range []struct {
		old, new string
	}{
		{"offset = 0x2, ", ""},
		{"offset = 0x10", "offset = 0x5"},
		{"data = \"BA DC FE DC\"", "data = \"DCA0\""},
		{"data = \"BA DC FE DC\"", "data = \"DC A0\", expected = \"BA DC\""},
		{"hunks = [", "offset = 0x2\ndata = \"\"\nhunks = ["},
	} {
		item := bytes.Replace(text, []byte(invalid.old), []byte(invalid.new), 1)
		if bytes.Equal(item, text) {
			t.Fatalf("invalid test did not alter %q", invalid.old)
		}
		if _, err := read_patch_toml(bytes.NewReader(item), "test", "Scores", 33, fingerprint, code); err == nil {
			t.Fatal("accepted malformed patch TOML")
		}
	}
	legacy := fmt.Sprintf(`
[ROM]
fingerprint = %q
binary_sha256 = "%x"
[[ROM.patches]]
setname = "test"
altversion = "Scores"
offset = 2
data = "BA DC FE DC"
[[ROM.patches]]
setname = "test"
altversion = "Scores"
offset = 16
data = %q
`, fingerprint, sha256.Sum256(code), want[1].Data)
	got, err = read_patch_toml(strings.NewReader(legacy), "test", "Scores", 33, fingerprint, code)
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("legacy manifest: patches %+v, error %v", got, err)
	}
}
