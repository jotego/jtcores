/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import (
	"fmt"
	"slices"
	"strconv"
	"strings"

	"jotego/jtframe/macros"
)

// pocket_def_dipsw converts the MRA default string, which lists the bytes
// starting with bits 7-0, to the 32-bit value of the DIP switch register
func pocket_def_dipsw(mra_dips string) int {
	value := 0
	for k, each := range strings.Split(mra_dips, ",") {
		if k > 3 {
			break
		}
		b, e := strconv.ParseUint(strings.TrimSpace(each), 16, 8)
		if e != nil {
			fmt.Printf("Warning: Pocket: bad DIP default byte '%s' in '%s'\n", each, mra_dips)
			b = 0xff
		}
		value |= int(b) << (8 * k)
	}
	return value
}

func pocket_dip_interact(machine *MachineXML, cfg Mame2MRA, def_dipsw, def_bits int, dipcnt *int, i *Interact) {
	maxdip := DIP_LIMIT
	if machine.Display.Rotate != 0 {
		maxdip--
	} // vertical games use one more option to choose the screen orientation
	if macros.IsSet("JTFRAME_LEVER") {
		maxdip--
	} // the Gear button option takes one more entry
	if macros.IsSet("JTFRAME_OSD_QSOUND") {
		maxdip--
	}
	pocket_mame_dips(machine, cfg, def_dipsw, def_bits, dipcnt, maxdip, i)
	pocket_extra_dips(machine, cfg, def_dipsw, dipcnt, maxdip, i)
}

// convert DIP definitions to the interact JSON format. The defaults come from
// the MRA value, which includes the TOML overrides. Switches beyond the def_bits
// bits that the MRA value defines keep the MAME default
func pocket_mame_dips(machine *MachineXML, cfg Mame2MRA, def_dipsw, def_bits int, dipcnt *int, maxdip int, i *Interact) {
	for _, each := range cfg.Dipsw.user_dips(machine) {
		if each.deleted {
			continue
		}
		if cfg.verbose {
			fmt.Printf("\t%-16s %02d:%02d -> 0x%06x\n", each.Name, each.msb, each.lsb, each.full_mask)
		}
		tr := func(v int) int {
			return v << each.offset
		}
		field := (def_dipsw & each.full_mask) >> each.offset
		// index of the option matching the MRA value, or the MAME default
		mra_default := func() int {
			mame, found := 0, -1
			for k, v := range each.Dipvalue {
				if v.Default == "yes" {
					mame = k
				}
				if v.Value == field && found < 0 {
					found = k
				}
			}
			defined := each.full_mask>>def_bits == 0
			switch {
			case !defined || found < 0:
				if defined {
					fmt.Printf("Warning: Pocket: DIP sw '%s' default %X in %s matches no option\n", each.Name, field, machine.Name)
				}
				return mame
			case each.Dipvalue[mame].Value == field:
				return mame // options may share a value
			default:
				return found
			}
		}
		o := OSDVariable{
			Name:    each.Name,
			Id:      *dipcnt,
			Type:    "list",
			Enabled: true,
			Persist: true,
			Address: "0xfa000000",
			Mask:    fmt.Sprintf("0x%X", uint(^each.full_mask)&0xffffffff),
			Options: []NameValue{},
		}
		if len(each.Dipvalue) == 2 &&
			((each.Dipvalue[0].Name == "Off" && each.Dipvalue[1].Name == "On") ||
				(each.Dipvalue[1].Name == "Off" && each.Dipvalue[0].Name == "On") ||
				(each.Dipvalue[0].Name == "Yes" && each.Dipvalue[1].Name == "No") ||
				(each.Dipvalue[0].Name == "No" && each.Dipvalue[1].Name == "Yes")) {
			o.Type = "check"
			o.Options = nil
			// Defaultval 1 selects Value (On/Yes)
			first_off := each.Dipvalue[0].Name == "Off" || each.Dipvalue[0].Name == "No"
			if first_off {
				o.ValueOff = tr(each.Dipvalue[0].Value)
				o.Value = tr(each.Dipvalue[1].Value)
			} else {
				o.ValueOff = tr(each.Dipvalue[1].Value)
				o.Value = tr(each.Dipvalue[0].Value)
			}
			o.Defaultval = mra_default()
			if !first_off {
				o.Defaultval ^= 1
			}
		} else {
			for _, andeach := range each.Dipvalue {
				v := NameValue{
					Name:  andeach.Name,
					Value: fmt.Sprintf("0x%X", tr(andeach.Value)),
				}
				o.Options = append(o.Options, v)
			}
			o.Defaultval = mra_default()
		}
		if *dipcnt < maxdip { // Hard limit of 16 items in total, minus 2 pre-used values
			i.Variables = append(i.Variables, o)
		} else {
			fmt.Printf("Pocket: skipping DIP switch %s (in %s). Not enough room in JSON\n", each.Name, machine.Name)
		}
		*dipcnt++
	}
}

func pocket_extra_dips(machine *MachineXML, cfg Mame2MRA, def_dipsw int, dipcnt *int, maxdip int, i *Interact) {
	for _, each := range cfg.Dipsw.Extra {
		if each.Match(machine) == 0 || !each.for_target(pocket_target) {
			continue
		}
		o := OSDVariable{
			Name:    each.Name,
			Id:      *dipcnt,
			Type:    "list",
			Enabled: true,
			Persist: true,
			Address: "0xfa000000",
			Mask:    fmt.Sprintf("0x%X", dip_mask(each.Bits)),
			Options: []NameValue{},
		}
		lwr := strings.ToLower(each.Options)
		bit0, _ := strconv.ParseInt(strings.Split(each.Bits, ",")[0], 10, 64)
		tr := func(v int) int {
			return v << bit0
		}
		if lwr == "off,on" || lwr == "on,off" {
			// Default value taken from MRA. Defaultval 1 selects Value (On)
			o.Type = "check"
			o.Options = nil
			bit := (def_dipsw >> bit0) & 1
			if lwr == "off,on" {
				o.ValueOff = tr(0)
				o.Value = tr(1)
				o.Defaultval = bit
			} else {
				o.ValueOff = tr(1)
				o.Value = tr(0)
				o.Defaultval = bit ^ 1
			}
		} else {
			for cnt, opt := range strings.Split(each.Options, ",") {
				v := NameValue{
					Name:  opt,
					Value: fmt.Sprintf("0x%X", tr(cnt)),
				}
				o.Options = append(o.Options, v)
			}
			// Default value taken from MRA
			o.Defaultval = (def_dipsw &^ dip_mask(each.Bits)) >> bit0
		}
		if *dipcnt < maxdip { // Hard limit of 16 items in total, minus 2 pre-used values
			i.Variables = append(i.Variables, o)
		} else {
			fmt.Printf("Pocket: skipping DIP switch %s (in %s). Not enough room in JSON\n", each.Name, machine.Name)
		}
		*dipcnt++
	}
}

// Interact id of the JTFRAME_LEVER option. Like the Default entry (1015), it
// does not take a positional id, so adding the lever does not shift DIP ids
const POCKET_LEVER_ID = 1014
const POCKET_QSOUND_ID = 1013

func pocket_parse_dips(machine *MachineXML, cfg Mame2MRA, def_dipsw string, clone bool, coremod int) (i Interact) {
	i = Interact{
		setname:   machine.Name,
		desc:      machine.Description,
		clone:     clone,
		Magic:     APF_Version,
		Variables: make([]OSDVariable, 0, 16),
		Messages:  []string{},
	}
	dipcnt := 0
	if machine.Display.Rotate != 0 {
		o := OSDVariable{
			Name:       "Rotate screen",
			Id:         dipcnt,
			Type:       "check",
			Enabled:    true,
			Persist:    true,
			Address:    "0xfb000000",
			Mask:       fmt.Sprintf("0x%X", ^(uint32(1) << 2)), // bit defined in $JTFRAME/doc/osd.md
			Defaultval: 4,
			Value:      4,
		}
		i.Variables = append(i.Variables, o)
		dipcnt++
	}
	if macros.IsSet("JTFRAME_JOY1_POS") {
		o := OSDVariable{
			Name:       "Player 1 is",
			Id:         dipcnt,
			Type:       "list",
			Enabled:    true,
			Persist:    true,
			Address:    "0xfb000000",
			Mask:       fmt.Sprintf("0x%X", ^(uint32(3) << 18)), // bit defined in $JTFRAME/doc/osd.md
			Defaultval: 0,
			Options: []NameValue{
				{Name: "First", Value: "0x00000"},
				{Name: "Second", Value: "0x40000"},
				{Name: "Third", Value: "0x80000"},
				{Name: "Fourth", Value: "0xC0000"},
			},
		}
		i.Variables = append(i.Variables, o)
		dipcnt++
	}
	if macros.IsSet("JTFRAME_OSD_VOL") {
		o := OSDVariable{
			Name:       "FX Volume",
			Id:         dipcnt,
			Type:       "list",
			Enabled:    true,
			Persist:    true,
			Address:    "0xfb000000",
			Mask:       fmt.Sprintf("0x%X", ^(uint32(3) << 6)), // bit defined in $JTFRAME/doc/osd.md
			Defaultval: 0,
			Options: []NameValue{
				{Name: "high", Value: "0x00"},
				{Name: "very high", Value: "0x40"},
				{Name: "very low", Value: "0x80"},
				{Name: "low", Value: "0xc0"},
			},
		}
		i.Variables = append(i.Variables, o)
		dipcnt++
	}
	if macros.IsSet("JTFRAME_DIAL") && machine.Dial() {
		o := OSDVariable{
			Name:       "Dial sensitivity",
			Id:         dipcnt,
			Type:       "list",
			Enabled:    true,
			Persist:    true,
			Address:    "0xfb000004",
			Mask:       fmt.Sprintf("0x%X", ^uint32(3)), // bit defined in $JTFRAME/doc/osd.md
			Defaultval: 3,
			Options: []NameValue{
				{Name: "very high", Value: "0x1"}, // see jtframe_dial
				{Name: "high", Value: "0x0"},
				{Name: "low", Value: "0x3"},
				{Name: "very low", Value: "0x2"},
			},
		}
		i.Variables = append(i.Variables, o)
		dipcnt++
	}
	if macros.IsSet("JTFRAME_LEVER") {
		o := OSDVariable{
			Name:       "Gear button",
			Id:         POCKET_LEVER_ID, // fixed, so DIP switch ids do not move
			Type:       "list",
			Enabled:    true,
			Persist:    true,
			Address:    "0xfb000004",
			Mask:       fmt.Sprintf("0x%X", ^(uint32(1) << (62 - 32))), // bit defined in $JTFRAME/doc/osd.md
			Defaultval: 0,
			Options: []NameValue{
				{Name: "Toggle", Value: "0x0"}, // see jtframe_lever
				{Name: "Hold", Value: "0x40000000"},
			},
		}
		i.Variables = append(i.Variables, o)
	}
	if macros.IsSet("JTFRAME_LIGHTGUN") && ((coremod & 0x2) != 0) {
		o := OSDVariable{
			Name:       "Lightgun sensitivity",
			Id:         dipcnt,
			Type:       "list",
			Enabled:    true,
			Persist:    true,
			Address:    "0xfb000004",
			Mask:       fmt.Sprintf("0x%X", ^uint32(3)), // bit defined in $JTFRAME/doc/osd.md
			Defaultval: 3,
			Options: []NameValue{
				{Name: "very high", Value: "0x1"}, // see jtframe_lightgun_joyemu
				{Name: "high", Value: "0x0"},
				{Name: "low", Value: "0x3"},
				{Name: "very low", Value: "0x2"},
			},
		}
		i.Variables = append(i.Variables, o)
		dipcnt++
	}
	if macros.IsSet("JTFRAME_OSD_QSOUND") {
		i.Variables = append(i.Variables, OSDVariable{
			Name:    "Dock QSound",
			Id:      POCKET_QSOUND_ID,
			Type:    "list",
			Enabled: true,
			Persist: true,
			Address: "0xfb000000",
			Mask:    fmt.Sprintf("0x%X", ^(uint32(3) << 14)),
			Options: []NameValue{
				{Name: "TV/Line", Value: "0x0"},
				{Name: "Headphones", Value: "0x4000"},
				{Name: "Cabinet", Value: "0x8000"},
			},
		})
	}
	if len(machine.Dipswitch) == 0 && len(cfg.Dipsw.Extra) == 0 {
		return i
	}

	def_int := pocket_def_dipsw(def_dipsw)
	def_bits := 8 * len(strings.Split(def_dipsw, ","))
	pocket_dip_interact(machine, cfg, def_int, def_bits, &dipcnt, &i)
	i.Variables = append(i.Variables, OSDVariable{
		Name:       "Default",
		Id:         1015,
		Type:       "number_u32",
		Enabled:    false,
		Persist:    false,
		Address:    "0xfa000000",
		Writeonly:  true,
		Defaultval: def_int,
	})
	return i
}

func pocket_button_map(machine *MachineXML, cfg Mame2MRA) MemWrite {
	value := 0x543210 // Identity mapping, also clears the previous game's map.
	selected := cfg.select_buttons(machine)
	if selected != nil && selected.Map != "" {
		value = 0xffffff
		names := strings.Split(selected.Names, ",")
		for k, key := range selected.Map {
			if k >= cfg.Buttons.Core {
				break
			}
			if strings.TrimSpace(names[k]) == "-" {
				continue
			}
			index := strings.IndexRune("ABXYLR", key)
			value = (value & ^(15 << (4 * k))) | (index << (4 * k))
		}
	}
	return MemWrite{Address: "0xfc000000", Data: fmt.Sprintf("0x%06X", value)}
}

func pocket_parse_inputs(machine *MachineXML, cfg Mame2MRA) (i InputMap) {
	selected := cfg.select_buttons(machine)
	buttons, button_map := "", ""
	if selected != nil {
		buttons, button_map = selected.Names, selected.Map
	}
	if buttons == "" && len(machine.Input.Control) > 0 {
		// No button information in the toml file, get it from MAME
		for k := 0; k < machine.Input.Control[0].Buttons; k++ {
			if k != 0 {
				buttons = buttons + ","
			}
			buttons = fmt.Sprintf("%sbutton %d", buttons, k)
		}
	}
	var mappers []ContMapping
	keys := []string{
		"pad_btn_a",
		"pad_btn_b",
		"pad_btn_x",
		"pad_btn_y",
		"pad_trig_l",
		"pad_trig_r",
	}
	for k, each := range strings.Split(buttons, ",") {
		key := keys[k]
		if button_map != "" {
			if k >= cfg.Buttons.Core {
				break
			}
			if strings.TrimSpace(each) == "-" {
				continue
			}
			key = keys[strings.IndexByte("ABXYLR", button_map[k])]
		}
		mappers = append(mappers, ContMapping{
			Id:   k,
			Name: each,
			Key:  key,
		})
		if k == len(keys)-1 {
			break
		}
	}
	i = InputMap{
		Magic: APF_Version,
		Controllers: []Controller{
			{
				Type:     "default",
				Mappings: mappers,
			},
		},
		desc: machine.Description,
	}
	i.clone = machine.Cloneof != "" && !slices.Contains(cfg.Parse.Main_setnames, machine.Name)
	return i
}
