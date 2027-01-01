/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package mra

import "fmt"

type pocket_crop struct {
	width, height int
}

func (pck *pocket_run) add_crop(setname string, coremod int) error {
	crop, is_wide := decode_crop(uint(coremod))
	if !crop.is_active() {
		return nil
	}
	shared := &pck.narrow_crop
	if is_wide {
		shared = &pck.wide_crop
	}
	if shared.is_active() && *shared != crop {
		return fmt.Errorf("%s: a %dx%d black frame cannot share the Pocket scaler modes with the %dx%d one of another game in the core",
			setname, crop.width, crop.height, shared.width, shared.height)
	}
	*shared = crop
	return nil
}

func decode_crop(coremod uint) (crop pocket_crop, is_wide bool) {
	mod := coreMOD{coremod: coremod}
	hframe, vframe := mod.get_frame(COREMOD_HFRAME_BIT), mod.get_frame(COREMOD_VFRAME_BIT)
	crop = pocket_crop{width: crop_size(hframe), height: crop_size(vframe)}
	is_wide = (hframe|vframe)&2 != 0
	return crop, is_wide
}

func crop_size(frame int) int {
	switch frame {
	case COREMOD_8PXL_FRAME:
		return 16
	case COREMOD_16PXL_FRAME:
		return 32
	default:
		return 0
	}
}

func (crop pocket_crop) is_active() bool {
	return crop != pocket_crop{}
}

func (pck *pocket_run) set_scaler_modes() {
	narrow, wide := pck.narrow_crop, pck.wide_crop
	crop_90 := narrow
	if !narrow.is_active() {
		crop_90 = wide
	}
	video := &pck.meta.Video
	full := video.Scaler_modes[0]
	// Scaler video modes
	// 0 = no rotation, no clip
	// 1 = 270 rot, 2=90 rot
	// 3 = no rot, -16 clip
	// 4 = 270 rot, 5=90 rot
	// 6 = no rot, -32 clip
	// 7 = 270 rot
	video.Scaler_modes = []Scaler_modes{
		full.fit(pocket_crop{}, 0),
		full.fit(pocket_crop{}, 270),
		full.fit(pocket_crop{}, 90),
		full.fit(narrow, 0),
		full.fit(narrow, 270),
		full.fit(crop_90, 90),
		full.fit(wide, 0),
		full.fit(wide, 270),
	}
}

func (mode Scaler_modes) fit(crop pocket_crop, rotation int) Scaler_modes {
	mode.Width -= crop.width
	mode.Height -= crop.height
	mode.Rotation = rotation
	return mode
}
