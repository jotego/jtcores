/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"bytes"
	"crypto/sha256"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"

	"jotego/jtframe/common"
	"jotego/jtframe/macros"
	"jotego/jtframe/xmlnode"
)

type ROMPatch = struct {
	Selectable
	Altversion string
	Offset     int
	Data       string
	shared     bool
}

type patchSource struct {
	Format      string
	Profiles    string
	Assembly    string
	Patches     string
	Binaries    string
	Region      string
	Altversion  string
	Mister_only bool
	NvramSize   int
}

type patchHunk struct {
	Offset *int
	Data   string
}

// Merge the usable generated patches with the inline TOML data and report
// errors separately so ordinary generation can still emit stock MRAs.
func (args *Args) build_patch_sources(machines []ParsedMachine) (asset_errors, fatal error) {
	args.stale_patch_mras = make(map[string]bool)
	if args.SkipMRA && !args.GeneratePatches {
		return nil, nil
	}
	cfg := &args.mra_cfg
	base := filepath.Dir(TomlPath(args.Core))
	seen := make(map[string]bool)
	for _, source := range cfg.ROM.Patch_sources {
		if seen[source.Altversion] || source.Patches == "" ||
			source.NvramSize < 0 || (args.GeneratePatches && (source.Profiles == "" || source.Assembly == "")) {
			return nil, fmt.Errorf("invalid ROM.patch_sources entry %q", source.Altversion)
		}
		switch source.Format {
		case "cps2":
			if source.Altversion == "" || source.Binaries == "" || source.Region == "" {
				return nil, fmt.Errorf("CPS2 patch sources need an alternate name, binaries and a region")
			}
			if cfg.Header.len < 64+macros.HEADER_BLOCK {
				return nil, fmt.Errorf("CPS2 patch sources require a ROM header of %d bytes or more, got %d", 64+macros.HEADER_BLOCK, cfg.Header.len)
			}
		case "m68k":
			if source.Altversion == "" && (source.Mister_only || source.NvramSize != 0) {
				return nil, fmt.Errorf("shared 68000 patches cannot change alternate MRA metadata")
			}
			if source.Profiles == "" || source.Binaries != "" || source.Region != "" {
				return nil, fmt.Errorf("plain 68000 patch sources need profiles and use in-ROM code")
			}
		default:
			return nil, fmt.Errorf("unknown ROM patch source format %q", source.Format)
		}
		seen[source.Altversion] = true
	}

	var selected []ParsedMachine
	for _, machine := range machines {
		if !args.is_skippable_setname(machine.machine.Name) {
			selected = append(selected, machine)
		}
	}
	for _, source := range cfg.ROM.Patch_sources {
		source.Profiles = filepath.Join(base, source.Profiles)
		source.Assembly = filepath.Join(base, source.Assembly)
		source.Patches = filepath.Join(base, source.Patches)
		source.Binaries = filepath.Join(base, source.Binaries)
		var err error
		switch source.Format {
		case "cps2":
			err = args.load_cps2_sources(source, selected)
		case "m68k":
			err = args.load_m68k_sources(source, selected)
		}
		if args.GeneratePatches && err != nil {
			return nil, err
		}
		asset_errors = common.JoinErrors(asset_errors, err)
	}
	return asset_errors, nil
}

func (args *Args) load_cps2_sources(source patchSource, selected []ParsedMachine) error {
	cfg := &args.mra_cfg
	if args.GeneratePatches {
		if _, err := os.Stat(source.Profiles); err != nil {
			return fmt.Errorf("variant %q: %w", source.Altversion, err)
		}
		jobs, err := prepare_cps2_jobs(source, args.Rom_path, selected)
		if err != nil {
			return err
		}
		if err := generate_cps2_patches(jobs); err != nil {
			return err
		}
		for _, job := range jobs {
			bin, toml := source.asset_paths(job.setname)
			if err := write_patch_asset(bin, job.code); err != nil {
				return err
			}
			if err := write_patch_toml(toml, job.patches, job.layout.fingerprint, job.code); err != nil {
				return err
			}
		}
	}
	var all_errors error
	for _, parsed := range selected {
		if parsed.err != nil || parsed.mra_xml == nil {
			continue
		}
		if err := cfg.load_cps2_asset(source, parsed); err != nil {
			args.stale_patch_mras[patch_variant_setname(parsed.machine.Name, source.Altversion)] = true
			all_errors = common.JoinErrors(all_errors, fmt.Errorf("%s %q skipped: %w", parsed.machine.Name, source.Altversion, err))
		}
	}
	return all_errors
}

func patch_variant_setname(setname, version string) string {
	suffix := strings.Join(strings.Fields(strings.ToLower(version)), "-")
	return setname + "-" + suffix
}

func (source patchSource) asset_paths(setname string) (binary, manifest string) {
	return filepath.Join(source.Binaries, setname+".bin"), filepath.Join(source.Patches, setname+".toml")
}

func (cfg *Mame2MRA) load_cps2_asset(source patchSource, parsed ParsedMachine) error {
	setname := parsed.machine.Name
	bin, toml := source.asset_paths(setname)
	code, bin_err := os.ReadFile(bin)
	manifest, toml_err := os.Open(toml)
	if os.IsNotExist(bin_err) && os.IsNotExist(toml_err) {
		return nil
	}
	if toml_err != nil {
		return toml_err
	}
	defer manifest.Close()
	if bin_err != nil {
		return bin_err
	}
	if len(code) == 0 || len(code)&1 != 0 || len(code) > cps2_score_size {
		return fmt.Errorf("invalid score PROM size %d in %s", len(code), bin)
	}
	layout, err := cps2_rom_layout(parsed)
	if err != nil {
		return err
	}
	if err := source.validate_variant(parsed.mra_xml); err != nil {
		return err
	}
	patches, err := read_patch_toml(manifest, setname, source.Altversion, layout.size, layout.fingerprint, code)
	if err != nil {
		return fmt.Errorf("%s: %w", toml, err)
	}
	cfg.ROM.Patches = append(cfg.ROM.Patches, patches...)
	if cfg.ROM.region_data == nil {
		cfg.ROM.region_data = make(map[rom_region_key][]byte)
	}
	key := rom_region_key{setname: setname, altversion: source.Altversion, region: source.Region}
	cfg.ROM.region_data[key] = code
	return nil
}

func read_patch_toml(file io.Reader, setname, altversion string, limit int, fingerprint string, code []byte) ([]ROMPatch, error) {
	var document struct {
		ROM struct {
			Fingerprint   string
			Binary_sha256 string
			Patches       []struct {
				Setname, Altversion string
				Hunks               []patchHunk
				Offset              *int
				Data                *string
			}
		}
	}
	if err := decode_toml(file, &document); err != nil {
		return nil, err
	}
	if document.ROM.Fingerprint != fingerprint {
		return nil, fmt.Errorf("stock ROM fingerprint has changed")
	}
	if code == nil {
		if document.ROM.Binary_sha256 != "" {
			return nil, fmt.Errorf("unexpected binary checksum for in-ROM patches")
		}
	} else if document.ROM.Binary_sha256 != fmt.Sprintf("%x", sha256.Sum256(code)) {
		return nil, fmt.Errorf("score PROM binary does not match the generated patches")
	}
	if len(document.ROM.Patches) == 0 {
		return nil, fmt.Errorf("empty ROM.patches")
	}
	patches := make([]ROMPatch, 0, len(document.ROM.Patches))
	end := 0
	for _, patch := range document.ROM.Patches {
		if patch.Setname != setname || patch.Altversion != altversion {
			return nil, fmt.Errorf("invalid patch identity for %s", setname)
		}
		hunks := patch.Hunks
		if hunks == nil && patch.Data != nil {
			// Older manifests stored one offset and byte string per entry.
			hunks = []patchHunk{{Offset: patch.Offset, Data: *patch.Data}}
		} else if len(hunks) == 0 || patch.Offset != nil || patch.Data != nil {
			return nil, fmt.Errorf("invalid patch hunks for %s", setname)
		}
		for _, hunk := range hunks {
			fields := strings.Fields(hunk.Data)
			if len(fields) == 0 || hunk.Offset == nil || *hunk.Offset < end || *hunk.Offset > limit || len(fields) > limit-*hunk.Offset {
				return nil, fmt.Errorf("invalid patch range for %s", setname)
			}
			entry := ROMPatch{Setname: setname, Altversion: altversion, Offset: *hunk.Offset}
			runs, err := split_patch_data(entry, fields)
			if err != nil {
				return nil, fmt.Errorf("%s: %w", setname, err)
			}
			patches = append(patches, runs...)
			end = *hunk.Offset + len(fields)
		}
	}
	if len(patches) == 0 {
		return nil, fmt.Errorf("ROM.patches contains no replacement bytes")
	}
	return patches, nil
}

func write_patch_toml(path string, patches []ROMPatch, fingerprint string, code []byte) error {
	if len(patches) == 0 {
		return fmt.Errorf("%s: empty ROM.patches", path)
	}
	setname, altversion := patches[0].Setname, patches[0].Altversion
	var text bytes.Buffer
	text.WriteString("# Generated with jtframe mra --patch. Edit the assembly or profile instead.\n")
	fmt.Fprintf(&text, "\n[ROM]\nfingerprint = %q\n", fingerprint)
	max_gap := 2
	if code != nil {
		fmt.Fprintf(&text, "binary_sha256 = %q\n", fmt.Sprintf("%x", sha256.Sum256(code)))
	} else {
		// In-ROM variants can edit every fourth word of an input stream.
		max_gap = 8
	}
	fmt.Fprintf(&text, "\n[[ROM.patches]]\nsetname = %q\naltversion = %q\nhunks = [\n", setname, altversion)
	for _, patch := range compact_patch_runs(patches, max_gap) {
		if patch.Setname != setname || patch.Altversion != altversion {
			return fmt.Errorf("%s: mixed patch identities", path)
		}
		fmt.Fprintf(&text, "    { offset = 0x%X, data = ", patch.Offset)
		tokens := strings.Fields(patch.Data)
		if len(tokens) > 16 {
			text.WriteString("\"\"\"\n")
			for start := 0; start < len(tokens); start += 16 {
				fmt.Fprintf(&text, "        %s\n", strings.Join(tokens[start:min(start+16, len(tokens))], " "))
			}
			text.WriteString("    \"\"\"")
		} else {
			fmt.Fprintf(&text, "%q", patch.Data)
		}
		text.WriteString(" },\n")
	}
	text.WriteString("]\n")
	return write_patch_asset(path, text.Bytes())
}

// Keep short gaps readable in the generated TOML without recording stock bytes.
func compact_patch_runs(patches []ROMPatch, max_gap int) []ROMPatch {
	var compact []ROMPatch
	for _, patch := range patches {
		patch.Data = strings.Join(strings.Fields(patch.Data), " ")
		if len(compact) != 0 {
			last := &compact[len(compact)-1]
			end := last.Offset + len(strings.Fields(last.Data))
			gap := patch.Offset - end
			if gap >= 0 && gap <= max_gap && patch.Setname == last.Setname && patch.Altversion == last.Altversion {
				last.Data += " " + strings.Repeat("?? ", gap) + patch.Data
				continue
			}
		}
		compact = append(compact, patch)
	}
	return compact
}

func write_patch_asset(path string, data []byte) error {
	if previous, err := os.ReadFile(path); err == nil && bytes.Equal(previous, data) {
		return nil
	}
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0775); err != nil {
		return err
	}
	file, err := os.CreateTemp(dir, ".jtframe-asset-*")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	_, write_err := file.Write(data)
	close_err := file.Close()
	if write_err != nil {
		return write_err
	}
	if close_err != nil {
		return close_err
	}
	if err := os.Chmod(file.Name(), 0644); err != nil {
		return err
	}
	return os.Rename(file.Name(), path)
}

func (cfg Mame2MRA) patch_variant(altversion string) patchSource {
	for _, source := range cfg.ROM.Patch_sources {
		if source.Altversion == altversion {
			return source
		}
	}
	return patchSource{}
}

// A small queue bounds how many unpacked ROMs are held between phases. Each
// job owns its buffers. Errors travel with the job to the ordered collector.
func patch_stage[T any](input <-chan T, workers int, run func(T)) <-chan T {
	output := make(chan T, 2)
	var group sync.WaitGroup
	for range workers {
		group.Go(func() {
			for job := range input {
				run(job)
				output <- job
			}
		})
	}
	go func() {
		group.Wait()
		close(output)
	}()
	return output
}

func rom_by_index(root *xmlnode.XMLNode, index string) *xmlnode.XMLNode {
	return root.MatchChild(func(node *xmlnode.XMLNode) bool {
		return node.GetName() == "rom" && node.GetAttr("index") == index
	})
}

// Validate the opt-in variant before the generator writes any release files.
func (source patchSource) validate_variant(root *xmlnode.XMLNode) error {
	if source.NvramSize == 0 {
		return nil
	}
	nvram := root.MatchChild(func(node *xmlnode.XMLNode) bool {
		return node.GetName() == "nvram" && node.GetAttr("index") == "2"
	})
	defaults := rom_by_index(root, "2")
	if nvram == nil || defaults == nil || len(defaults.GetChildren()) != 1 {
		return fmt.Errorf("variant %q needs a stock NVRAM section and inline defaults", source.Altversion)
	}
	size, err := strconv.Atoi(nvram.GetAttr("size"))
	part := defaults.GetChildren()[0]
	if err != nil || size <= 0 || size > source.NvramSize || part.GetName() != "part" ||
		part.GetAttr("name") != "" || len(rawdata2bytes(part.GetText())) != size {
		return fmt.Errorf("variant %q has incompatible NVRAM defaults", source.Altversion)
	}
	return nil
}

func (source patchSource) configure_variant(root, rom *xmlnode.XMLNode) {
	if source.Mister_only {
		root.AddNode("misteronly")
	}
	if source.NvramSize == 0 {
		return
	}
	part := rom_by_index(root, "2").GetChildren()[0]
	settings := rawdata2bytes(part.GetText())
	extended := make([]byte, source.NvramSize)
	copy(extended, settings)
	part.SetText("\n" + strings.TrimRight(hexdump(extended, 16), "\n") + "\n")
	root.MatchChild(func(node *xmlnode.XMLNode) bool {
		return node.GetName() == "nvram" && node.GetAttr("index") == "2"
	}).ChangeAttr("size", strconv.Itoa(source.NvramSize))
	// MiSTer reads this document in order. Upload the program after NVRAM.
	root.RmNode(rom)
	root.InsertNode(*rom)
}
