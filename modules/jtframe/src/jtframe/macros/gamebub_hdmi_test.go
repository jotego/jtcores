// SPDX-License-Identifier: GPL-3.0-or-later

package macros

import "testing"

func TestGameBubExactHDMIProfiles(t *testing.T) {
	restore := Backup()
	t.Cleanup(restore)

	tests := []struct {
		name                    string
		clock                   int
		sourceH, sourceV, div   string
		hdmiH, hdmiV, serialDiv string
		mult, audioStep         string
		override                string
		wantError               bool
	}{
		{name: "Standard only without fixed raster", clock: 96_022_727, hdmiH: "858", hdmiV: "525"},
		{name: "Double Dragon", clock: 48_000_000, sourceH: "384", sourceV: "272", div: "8", hdmiH: "865", hdmiV: "544"},
		{name: "GNG", clock: 48_000_000, sourceH: "384", sourceV: "262", div: "8", hdmiH: "865", hdmiV: "524"},
		{name: "CPS", clock: 96_022_727, sourceH: "512", sourceV: "262", div: "12", hdmiH: "864", hdmiV: "524", serialDiv: "8", mult: "11.250", audioStep: "59638"},
		{name: "Bomb Jack", clock: 48_379_630, sourceH: "384", sourceV: "264", div: "8", hdmiH: "864", hdmiV: "528", serialDiv: "6"},
		{name: "FairyLand Story", clock: 49_147_727, sourceH: "384", sourceV: "272", div: "8", hdmiH: "864", hdmiV: "544", serialDiv: "6"},
		{name: "OutRun", clock: 50_347_222, sourceH: "400", sourceV: "262", div: "8", hdmiH: "860", hdmiV: "524", serialDiv: "6"},
		{name: "Rastan", clock: 53_365_385, sourceH: "424", sourceV: "263", div: "8", hdmiH: "901", hdmiV: "526", serialDiv: "8"},
		{name: "GNG pixel clock override", clock: 48_000_000, sourceH: "384", sourceV: "262", div: "6", hdmiH: "858", hdmiV: "525", override: "JTFRAME_PXLCLK=8"},
		{name: "PLL override", clock: 48_379_630, sourceH: "384", sourceV: "262", div: "8", hdmiH: "858", hdmiV: "525", override: "JTFRAME_PLL=JTFRAME_PLL6048"},
		{name: "unsupported height", clock: 48_000_000, sourceH: "384", sourceV: "312", div: "8", hdmiH: "858", hdmiV: "525"},
		{name: "incomplete raster", clock: 48_000_000, sourceH: "384", div: "8", wantError: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			MakeFromMap(map[string]string{"GAMEBUB_HDMI_NATIVE": "1", "GAMEBUB_HDMI_MMCM_SER_DIV": "8"})
			if tc.sourceH != "" {
				Set("JTFRAME_HTOTAL", tc.sourceH)
			}
			if tc.sourceV != "" {
				Set("JTFRAME_VTOTAL", tc.sourceV)
			}
			Set("JTFRAME_HSIZE_DIV", tc.div)
			err := make_gamebub_hdmi(tc.clock, gamebub_hdmi_clock_override([]string{"JTFRAME_RELEASE", tc.override}))
			if (err != nil) != tc.wantError {
				t.Fatalf("make_gamebub_hdmi: %v", err)
			}
			if tc.wantError {
				return
			}
			if Get("GAMEBUB_HDMI_HTOTAL") != tc.hdmiH || Get("GAMEBUB_HDMI_VTOTAL") != tc.hdmiV ||
				IsSet("GAMEBUB_HDMI_NATIVE") != (tc.hdmiV != "525") || Get("GAMEBUB_HDMI_MMCM_SER_DIV") != tc.serialDiv {
				t.Fatalf("unexpected HDMI profile: %v", macros)
			}
			if tc.mult != "" && (Get("GAMEBUB_HDMI_MMCM_MULT") != tc.mult || Get("GAMEBUB_HDMI_AUDIO_STEP") != tc.audioStep) {
				t.Fatalf("unexpected MMCM or audio parameters: %v", macros)
			}
		})
	}
}
