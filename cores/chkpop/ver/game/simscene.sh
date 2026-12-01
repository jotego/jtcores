#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 1-12-2026
set -euo pipefail
exec "$(dirname "$0")/sim.sh" --scene "$@"
