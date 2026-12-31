// SPDX-License-Identifier: GPL-3.0-or-later

package macros

import (
	"fmt"
	"math"
	"strconv"
	"strings"
)

const (
	gamebubStandardPixelHz = 27_031_250
	gamebubHDMIMinHTotal   = 858
	gamebubHDMIMaxHTotal   = 960
	gamebubHDMIStandardV   = 525
)

func gamebub_hdmi_clock_override(defs []string) bool {
	for _, def := range defs {
		name, _, _ := strings.Cut(def, "=")
		switch name {
		case "JTFRAME_PLL", "JTFRAME_SDRAM96", "JTFRAME_MCLK", "JTFRAME_PXLCLK", "JTFRAME_HSIZE_DIV":
			return true
		}
	}
	return false
}

// Derive the Native profile after JTFRAME has resolved the system clock and
// pixel divider. The transmitter reads two HDMI lines per source line.
func make_gamebub_hdmi(systemHz int, clockOverride bool) error {
	Remove("GAMEBUB_HDMI_NATIVE", "GAMEBUB_HDMI_MMCM_MULT", "GAMEBUB_HDMI_MMCM_PERIOD",
		"GAMEBUB_HDMI_MMCM_DIV", "GAMEBUB_HDMI_MMCM_SER_DIV", "GAMEBUB_HDMI_AUDIO_STEP")
	Set("GAMEBUB_HDMI_HTOTAL", strconv.Itoa(gamebubHDMIMinHTotal))
	Set("GAMEBUB_HDMI_VTOTAL", strconv.Itoa(gamebubHDMIStandardV))
	if clockOverride || !IsSet("JTFRAME_HTOTAL") && !IsSet("JTFRAME_VTOTAL") {
		return nil
	}

	sourceWidth, hErr := strconv.Atoi(Get("JTFRAME_HTOTAL"))
	sourceHeight, vErr := strconv.Atoi(Get("JTFRAME_VTOTAL"))
	if hErr != nil || vErr != nil || sourceWidth <= 0 || sourceHeight <= 0 {
		return fmt.Errorf("Game Bub: Native HDMI requires positive integer JTFRAME_HTOTAL and JTFRAME_VTOTAL values")
	}
	// The transmitter supports complete output rasters of 510–580 lines.
	if sourceHeight < 255 || sourceHeight > 290 {
		return nil
	}
	divider, err := strconv.Atoi(Get("JTFRAME_HSIZE_DIV"))
	if err != nil || divider < 2 {
		return fmt.Errorf("Game Bub: Native HDMI requires a valid JTFRAME_HSIZE_DIV")
	}
	if sourceWidth > 1024 || divider > 1024 || systemHz <= 0 {
		return nil
	}
	sourceLineCycles := sourceWidth * divider
	width := gamebub_hdmi_stock_total(systemHz, sourceLineCycles)
	if width == 0 {
		width = set_gamebub_hdmi_mmcm(systemHz, sourceLineCycles)
	}
	if width != 0 {
		Set("GAMEBUB_HDMI_HTOTAL", strconv.Itoa(width))
		Set("GAMEBUB_HDMI_VTOTAL", strconv.Itoa(sourceHeight*2))
		Set("GAMEBUB_HDMI_NATIVE", "1")
	}
	return nil
}

func gamebub_hdmi_stock_total(systemHz, sourceLineCycles int) int {
	denominator := int64(systemHz) * 2
	numerator := int64(gamebubStandardPixelHz) * int64(sourceLineCycles)
	width := numerator / denominator
	if numerator%denominator != 0 || width < gamebubHDMIMinHTotal || width > gamebubHDMIMaxHTotal {
		return 0
	}
	return int(width)
}

func set_gamebub_hdmi_mmcm(systemHz, sourceLineCycles int) int {
	// Prefer the shortest supported horizontal raster and the smallest legal
	// serializer divider. Both clock outputs share the same MMCM, with
	// integer dividers of serialDivider and 5*serialDivider.
	for width := gamebubHDMIMinHTotal; width <= gamebubHDMIMaxHTotal; width++ {
		for serialDivider := 1; serialDivider <= 128/5; serialDivider++ {
			numerator := 8 * 2 * width * 5 * serialDivider
			if numerator%sourceLineCycles != 0 {
				continue
			}
			eighths := numerator / sourceLineCycles
			vcoHz := float64(systemHz) * float64(eighths) / 8
			if eighths < 2*8 || eighths > 64*8 || vcoHz < 600_000_000 || vcoHz > 1_200_000_000 {
				continue
			}
			pixelHz := vcoHz / float64(5*serialDivider)
			audioStep := int(math.Round(96_000 * (1 << 24) / pixelHz))
			Set("GAMEBUB_HDMI_MMCM_MULT", fmt.Sprintf("%.3f", float64(eighths)/8))
			Set("GAMEBUB_HDMI_MMCM_PERIOD", fmt.Sprintf("%.6f", 1e9/float64(systemHz)))
			Set("GAMEBUB_HDMI_MMCM_DIV", "1")
			Set("GAMEBUB_HDMI_MMCM_SER_DIV", strconv.Itoa(serialDivider))
			Set("GAMEBUB_HDMI_AUDIO_STEP", strconv.Itoa(audioStep))
			return width
		}
	}
	return 0
}
