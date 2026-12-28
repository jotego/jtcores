/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

const APF_Version string = "APF_VER_1"

type Audio struct {
	Magic string `json:"magic"`
}

type Data_slots struct {
	Name       string   `json:"name"`
	Id         int      `json:"id"`
	Required   bool     `json:"required"`
	Parameters string   `json:"parameters"`
	Filename   string   `json:"filename,omitempty"`
	Extensions []string `json:"extensions"`
	// Size_exact   int      `json:"size_exact"`
	// Size_maximum int      `json:"size_maximum"`
	Address     string `json:"address"`
	Nonvolatile bool   `json:"nonvolatile"`
	// Deferload    bool     `json:"deferload"`
}

type Data struct {
	Magic      string       `json:"magic"`
	Data_slots []Data_slots `json:"data_slots"`
}

type NameValue struct {
	Name  string `json:"name"`
	Value string `json:"value"`
}

type OSDVariable struct {
	Name       string      `json:"name"`
	Id         int         `json:"id"`
	Type       string      `json:"type"`
	Enabled    bool        `json:"enabled"`
	Persist    bool        `json:"persist"`
	Writeonly  bool        `json:"writeonly,omitempty"`
	Address    string      `json:"address"`
	Defaultval int         `json:"defaultval"` // The 'check' type fails if this omitted for 0. See 1941 (JTCPS1)
	Value      int         `json:"value"`
	ValueOff   int         `json:"value_off,omitempty"`
	Mask       string      `json:"mask,omitempty"`
	Options    []NameValue `json:"options,omitempty"`
}

type Interact struct {
	setname   string
	desc      string
	Magic     string        `json:"magic"`
	Variables []OSDVariable `json:"variables"`
	Messages  []string      `json:"messages"`
	clone     bool
}

type Scaler_modes struct {
	Width    int `json:"width"`
	Height   int `json:"height"`
	Aspect_w int `json:"aspect_w"`
	Aspect_h int `json:"aspect_h"`
	Rotation int `json:"rotation"`
	Mirror   int `json:"mirror"`
}

type Display_mode struct {
	Id string `json:"id"`
}

type Video struct {
	Magic         string         `json:"magic"`
	Scaler_modes  []Scaler_modes `json:"scaler_modes"`
	Display_modes []Display_mode `json:"display_modes"`
}

type Metadata struct {
	Platform_ids []string `json:"platform_ids"`
	Shortname    string   `json:"shortname"`
	Description  string   `json:"description"`
	Author       string   `json:"author"`
	Url          string   `json:"url"`
	Version      string   `json:"version"`
	Date_release string   `json:"date_release"`
}

type Core struct {
	Magic     string     `json:"magic"`
	Metadata  Metadata   `json:"metadata"`
	Framework Framework  `json:"framework"`
	Cores     []CoreItem `json:"cores"`
}

type Dock struct {
	Supported     bool `json:"supported"`
	Analog_output bool `json:"analog_output"`
}

type Hardware struct {
	Link_port         bool `json:"link_port"`
	Cartridge_adapter int  `json:"cartridge_adapter"`
}

type Framework struct {
	Target_product   string   `json:"target_product"`
	Version_required string   `json:"version_required"`
	Sleep_supported  bool     `json:"sleep_supported"`
	Dock             Dock     `json:"dock"`
	Hardware         Hardware `json:"hardware"`
}

type CoreItem struct {
	Name     string `json:"name"`
	Id       int    `json:"id"`
	Filename string `json:"filename"`
}

type Variant struct {
	Magic        string   `json:"magic"`
	Variant_list []string `json:"variant_list"`
}

type CoreMetadata struct {
	Audio Audio `json:"audio"`
	Data  Data  `json:"data"`
	// The Pocket requires empty "input" and
	// "interact" keys in the metadata so
	// the individual per-asset ones are parsed
	// correctly. Empty means the full skeleton
	// with all the keys, but no values except
	// for magic
	Input    InputMap `json:"input"`
	Interact Interact `json:"interact"`
	Video    Video    `json:"video"`
	Core     Core     `json:"core"`
	Variants Variant  `json:"variants"`
	Updaters struct {
		Filename string `json:"filename"`
	} `json:"license"`
}

type ContMapping struct {
	Id   int    `json:"id"`
	Name string `json:"name"`
	Key  string `json:"key"`
}

type Controller struct {
	Type     string        `json:"type"`
	Mappings []ContMapping `json:"mappings"`
}

type InputMap struct {
	Magic       string       `json:"magic"`
	Controllers []Controller `json:"controllers"`
	desc        string
	clone       bool
}

type InstSlot struct {
	Id       int    `json:"id"`
	Filename string `json:"filename"`
	Md5      string `json:"md5,omitempty"`
}

type VariantSelect struct {
	Id     int  `json:"id"`
	Select bool `json:"select"`
}

type MemWrite struct {
	Address string `json:"address"`
	Data    string `json:"data"`
}

type CoreInstance struct {
	Magic          string        `json:"magic"`
	Variant_select VariantSelect `json:"variant_select"`
	Data_path      string        `json:"data_path"`
	Data_slots     []InstSlot    `json:"data_slots"`
	Memory_writes  []MemWrite    `json:"memory_writes"`
}

type CoreInstMeta struct {
	name, desc string
	mra        string
	clone      bool
	inst       CoreInstance
}

type Platform struct {
	Category     string `json:"category"`
	Name         string `json:"name"`
	Year         int    `json:"year"`
	Manufacturer string `json:"manufacturer"`
}
