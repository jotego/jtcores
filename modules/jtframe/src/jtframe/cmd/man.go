/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

package cmd

import "fmt"

func man_blurb(page, summary string) string {
	if summary == "" {
		return fmt.Sprintf("Use \"man %s\" for full documentation.", page)
	}
	return fmt.Sprintf("%s\n\nUse \"man %s\" for full documentation.", summary, page)
}
