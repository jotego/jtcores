/* SPDX-FileCopyrightText: 2027 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-1-2027 */

package mra

import (
	"fmt"
	"strconv"
	"strings"

	"jotego/jtframe/macros"
)

const (
	UNITY_VOLUME = 0x80
	MIN_VOLUME   = 0x10
	MAX_VOLUME   = 0xFF
)

func (cfg *Mame2MRA) game_volume(machine *MachineXML) int {
	k := bestMatch(len(cfg.Audio.Volume), func(k int) int {
		return cfg.Audio.Volume[k].Match(machine)
	})
	if k < 0 {
		return UNITY_VOLUME
	}
	return cfg.Audio.Volume[k].Value
}

func (cfg *Mame2MRA) validate_volume() error {
	if len(cfg.Audio.Volume) > 0 && cfg.Header.len == 0 {
		return fmt.Errorf("audio.volume needs JTFRAME_HEADER to be defined")
	}
	for _, each := range cfg.Audio.Volume {
		if each.Value < MIN_VOLUME || each.Value > MAX_VOLUME {
			return fmt.Errorf("audio.volume value 0x%X is not between 0x%X and 0x%X", each.Value, MIN_VOLUME, MAX_VOLUME)
		}
	}
	return nil
}

func (m *MRA) HeaderVolume() int {
	rom := m.FindROM(0)
	if rom == nil {
		return UNITY_VOLUME
	}
	inline := 0
	for _, part := range rom.Parts {
		data := strings.Fields(part.Text)
		if part.Name != "" || len(data) == 0 {
			continue
		}
		if inline++; inline < 2 {
			continue
		}
		volume, e := strconv.ParseInt(data[0], 16, 32)
		if e != nil || len(data) != macros.HEADER_BLOCK || volume < MIN_VOLUME {
			break
		}
		return int(volume)
	}
	return UNITY_VOLUME
}
