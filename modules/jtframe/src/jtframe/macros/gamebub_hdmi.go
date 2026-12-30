// SPDX-License-Identifier: GPL-3.0-or-later

package macros

import (
	"fmt"
	"math"
	"strconv"
)

const gamebubStandardPixelHz = 27_031_250

// Native profiles opt in with measured fixed source totals and a pixel
// divider. The transmitter reads two HDMI lines per source line.
func make_gamebub_hdmi(systemHz int) error {
	Remove("GAMEBUB_HDMI_NATIVE", "GAMEBUB_HDMI_MMCM_MULT", "GAMEBUB_HDMI_MMCM_PERIOD",
		"GAMEBUB_HDMI_MMCM_DIV", "GAMEBUB_HDMI_MMCM_SER_DIV", "GAMEBUB_HDMI_AUDIO_STEP")
	Set("GAMEBUB_HDMI_HTOTAL", "858")
	Set("GAMEBUB_HDMI_VTOTAL", "525")
	if IsSet("GAMEBUB_HDMI_STANDARD_ONLY") {
		return nil
	}

	keys := [...]string{
		"GAMEBUB_HDMI_SOURCE_HTOTAL", "GAMEBUB_HDMI_SOURCE_VTOTAL", "GAMEBUB_HDMI_SOURCE_DIV",
		"GAMEBUB_HDMI_NATIVE_HTOTAL", "GAMEBUB_HDMI_NATIVE_SERIAL_DIV",
	}
	var values [len(keys)]int
	var present [len(keys)]bool
	for i, key := range keys {
		value := Get(key)
		if !IsSet(key) {
			continue
		}
		n, err := strconv.Atoi(value)
		if err != nil || n <= 0 || n > 1024 {
			return fmt.Errorf("Game Bub: invalid %s=%q", key, value)
		}
		values[i], present[i] = n, true
	}

	if !IsSet("GAMEBUB_HDMI_SOURCE_MCLK") && present == [len(keys)]bool{} {
		return nil
	}
	profileHz, err := strconv.Atoi(Get("GAMEBUB_HDMI_SOURCE_MCLK"))
	if err != nil || profileHz <= 0 || !present[0] || !present[1] || !present[2] || present[3] != present[4] {
		return fmt.Errorf("Game Bub: Native HDMI requires the source clock and timing macros, and either both or neither MMCM profile macros")
	}
	// A command-line PLL override may change the source pixel divider.
	// A profile is qualified only at the tested system clock.
	if profileHz != systemHz {
		return nil
	}

	sourceWidth, sourceHeight, divider := values[0], values[1], values[2]
	height := sourceHeight * 2
	width := values[3]
	if !present[3] {
		denominator := int64(systemHz) * 2
		numerator := int64(gamebubStandardPixelHz) * int64(sourceWidth*divider)
		if numerator%denominator != 0 {
			return fmt.Errorf("Game Bub: the stock HDMI clock cannot match this source line rate exactly; specify a Native MMCM profile")
		}
		width = int(numerator / denominator)
	}
	if width < 858 || width > 960 || height < 510 || height > 580 || width == 858 && height == 525 {
		return fmt.Errorf("Game Bub: unsupported Native HDMI totals %dx%d", width, height)
	}

	if present[3] {
		if err := set_gamebub_hdmi_mmcm(systemHz, sourceWidth, divider, width, values[4]); err != nil {
			return err
		}
	}
	Set("GAMEBUB_HDMI_HTOTAL", strconv.Itoa(width))
	Set("GAMEBUB_HDMI_VTOTAL", strconv.Itoa(height))
	Set("GAMEBUB_HDMI_NATIVE", "1")
	return nil
}

func set_gamebub_hdmi_mmcm(systemHz, sourceWidth, divider, width, serialDivider int) error {
	// Both clocks come from the same MMCM. The integer output dividers
	// are serialDivider and 5*serialDivider, with an exact lock to twice
	// the source line rate. Check that the feedback ratio fits its 1/8-step
	// resolution before writing any clock settings.
	denominator := sourceWidth * divider
	eighths := 8 * 2 * width * 5 * serialDivider
	vcoHz := float64(systemHz) * float64(eighths) / float64(8*denominator)
	if serialDivider > 128/5 || eighths%denominator != 0 ||
		eighths/denominator < 2*8 || eighths/denominator > 64*8 ||
		vcoHz < 600_000_000 || vcoHz > 1_200_000_000 {
		return fmt.Errorf("Game Bub: no valid exact MMCM clock for %d pixels and serializer divider %d", width, serialDivider)
	}

	pixelHz := vcoHz / float64(5*serialDivider)
	audioStep := int(math.Round(96_000 * (1 << 24) / pixelHz))
	Set("GAMEBUB_HDMI_MMCM_MULT", fmt.Sprintf("%.3f", float64(eighths/denominator)/8))
	Set("GAMEBUB_HDMI_MMCM_PERIOD", fmt.Sprintf("%.6f", 1e9/float64(systemHz)))
	Set("GAMEBUB_HDMI_MMCM_DIV", "1")
	Set("GAMEBUB_HDMI_MMCM_SER_DIV", strconv.Itoa(serialDivider))
	Set("GAMEBUB_HDMI_AUDIO_STEP", strconv.Itoa(audioStep))
	return nil
}
