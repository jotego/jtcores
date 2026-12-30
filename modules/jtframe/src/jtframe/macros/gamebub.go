// SPDX-License-Identifier: GPL-3.0-or-later

package macros

import (
	"fmt"
	"strconv"
	"strings"
)

// Actual output frequencies in Hz, rounded after division. The two columns
// correspond to normal and JTFRAME_SDRAM96 builds of hdl/pllNNNN/pll.sv.
// The fast version can use a different VCO to keep SDRAM on an integer divider.
type gamebubHz struct{ system, display, spi int }

var gamebubPLLs = map[string][2]gamebubHz{
	"JTFRAME_PLL5000": {{40_000_000, 30_000_000, 171_428_571}, {80_000_000, 30_000_000, 171_428_571}},
	"JTFRAME_PLL6000": {{48_000_000, 30_000_000, 171_428_571}, {96_022_727, 29_340_278, 176_041_667}},
	"JTFRAME_PLL6048": {{48_379_630, 30_028_736, 174_166_667}, {96_759_259, 30_028_736, 174_166_667}},
	"JTFRAME_PLL6125": {{48_995_536, 29_823_370, 171_484_375}, {97_991_071, 29_823_370, 171_484_375}},
	"JTFRAME_PLL6144": {{49_147_727, 30_034_722, 180_208_333}, {98_295_455, 30_034_722, 180_208_333}},
	"JTFRAME_PLL6293": {{50_347_222, 30_208_333, 181_250_000}, {100_694_444, 30_208_333, 181_250_000}},
	"JTFRAME_PLL6443": {{51_562_500, 30_330_882, 171_875_000}, {103_125_000, 30_330_882, 171_875_000}},
	"JTFRAME_PLL6671": {{53_365_385, 30_163_043, 173_437_500}, {106_770_833, 30_505_952, 170_833_333}},
	"JTFRAME_PLL7000": {{55_989_583, 29_861_111, 179_166_667}, {111_979_167, 29_861_111, 179_166_667}},
	"JTFRAME_PLL7159": {{57_291_667, 30_330_882, 171_875_000}, {114_583_333, 30_330_882, 171_875_000}},
}

func make_gamebub_clocks() (int, error) {
	pll := strings.ToUpper(Get("JTFRAME_PLL"))
	if pll == "" {
		pll = "JTFRAME_PLL6000"
	}
	clocks, ok := gamebubPLLs[pll]
	if !ok {
		return 0, fmt.Errorf("Game Bub: unsupported JTFRAME_PLL=%s", pll)
	}
	hz := clocks[0]
	if IsSet("JTFRAME_SDRAM96") {
		hz = clocks[1]
	}
	Set(pll, "")
	Set("JTFRAME_MCLK", strconv.Itoa(hz.system))
	Set("GAMEBUB_DISPLAY_HZ", strconv.Itoa(hz.display))
	Set("GAMEBUB_SPI_HZ", strconv.Itoa(hz.spi))
	return hz.system, make_gamebub_hdmi(hz.system)
}

// Handwritten memory maps cannot tell us which addresses are writable.
func select_gamebub_sdram() {
	Remove("GAMEBUB_SDRAM_MIRROR")
	if IsSet("JTFRAME_SDRAM_CACHE") {
		Remove("GAMEBUB_SDRAM_INTERLEAVE", "JTFRAME_SDRAM_CONTROLLER")
	} else if IsSet("JTFRAME_SDRAM_LARGE") || !IsSet("JTFRAME_MEMGEN") || IsSet("GAMEBUB_SDRAM_INTERLEAVE") {
		Set("GAMEBUB_SDRAM_INTERLEAVE", "1")
		Set("JTFRAME_SDRAM_CONTROLLER", "jtframe_gamebub_sdram_interleave")
	} else {
		Set("GAMEBUB_SDRAM_MIRROR", "1")
		Set("JTFRAME_SDRAM_CONTROLLER", "jtframe_gamebub_sdram_mirror")
	}
}
