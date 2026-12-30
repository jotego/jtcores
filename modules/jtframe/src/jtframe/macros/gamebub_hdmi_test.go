// SPDX-License-Identifier: GPL-3.0-or-later

package macros

import "testing"

func TestGameBubExactHDMIProfiles(t *testing.T) {
	oldMacros, oldBare := macros, bare_macros
	t.Cleanup(func() { macros, bare_macros = oldMacros, oldBare })

	cps := map[string]string{
		"GAMEBUB_HDMI_SOURCE_MCLK":       "96022727",
		"GAMEBUB_HDMI_SOURCE_HTOTAL":     "512",
		"GAMEBUB_HDMI_SOURCE_VTOTAL":     "262",
		"GAMEBUB_HDMI_SOURCE_DIV":        "12",
		"GAMEBUB_HDMI_NATIVE_HTOTAL":     "864",
		"GAMEBUB_HDMI_NATIVE_SERIAL_DIV": "8",
	}
	tests := []struct {
		name      string
		baseHz    int
		input     map[string]string
		width     string
		height    string
		mult      string
		audioStep string
		enabled   bool
		wantError bool
	}{
		{name: "default", baseHz: 48_000_000, width: "858", height: "525"},
		{name: "PLL override uses Standard", baseHz: 48_000_000, input: cps, width: "858", height: "525"},
		{
			name: "stock clock for Double Dragon", baseHz: 48_000_000, enabled: true,
			input: map[string]string{"GAMEBUB_HDMI_SOURCE_MCLK": "48000000", "GAMEBUB_HDMI_SOURCE_HTOTAL": "384", "GAMEBUB_HDMI_SOURCE_VTOTAL": "272", "GAMEBUB_HDMI_SOURCE_DIV": "8"},
			width: "865", height: "544",
		},
		{
			name: "core-derived clock for CPS", baseHz: 96_022_727, input: cps, enabled: true,
			width: "864", height: "524", mult: "11.250", audioStep: "59638",
		},
		{
			name: "standard-only overrides Native", baseHz: 96_022_727, input: cps,
			width: "858", height: "525",
		},
		{
			name: "incomplete source tuple", baseHz: 48_000_000, wantError: true,
			input: map[string]string{"GAMEBUB_HDMI_SOURCE_HTOTAL": "384"},
		},
		{
			name: "nonexact stock clock", baseHz: 48_379_630, wantError: true,
			input: map[string]string{"GAMEBUB_HDMI_SOURCE_MCLK": "48379630", "GAMEBUB_HDMI_SOURCE_HTOTAL": "384", "GAMEBUB_HDMI_SOURCE_VTOTAL": "264", "GAMEBUB_HDMI_SOURCE_DIV": "8"},
		},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			macros, bare_macros = make(map[string]string), make(map[string]bool)
			for key, value := range test.input {
				Set(key, value)
			}
			if test.name == "standard-only overrides Native" {
				Set("GAMEBUB_HDMI_STANDARD_ONLY", "1")
				Set("GAMEBUB_HDMI_NATIVE", "1")
				Set("GAMEBUB_HDMI_MMCM_MULT", "11.25")
			}
			err := make_gamebub_hdmi(test.baseHz)
			if (err != nil) != test.wantError {
				t.Fatalf("make_gamebub_hdmi: %v", err)
			}
			if test.wantError {
				return
			}
			if Get("GAMEBUB_HDMI_HTOTAL") != test.width || Get("GAMEBUB_HDMI_VTOTAL") != test.height ||
				IsSet("GAMEBUB_HDMI_NATIVE") != test.enabled || Get("GAMEBUB_HDMI_MMCM_MULT") != test.mult ||
				Get("GAMEBUB_HDMI_AUDIO_STEP") != test.audioStep {
				t.Fatalf("unexpected HDMI profile: %v", macros)
			}
		})
	}
}
