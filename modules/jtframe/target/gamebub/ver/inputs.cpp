// SPDX-License-Identifier: GPL-3.0-or-later
#include "cabinet.h"
#include <cstdio>
#include <cstdlib>

// Advance on the arcade frame boundary, independent of repeated LCD scans.
extern "C" int gamebub_buttons(const char* path) {
    try {
        static CabinetScript script(path);
        if (script.done()) return -1;
        const auto& frame = script.next();
        if ((frame.inputs & ~0x7f5u) || frame.has_dipsw || !frame.cheats.empty() ||
            frame.dump || frame.tracing_on)
            throw std::runtime_error("Game Bub supports P1 directions, b1-b3, start and coin");
        const auto b = frame.inputs;
        return ((b >> 4) & 127) | ((b & 1) << 11) | ((b & 4) << 8);
    } catch (const std::exception& e) {
        std::fprintf(stderr, "%s: %s\n", path, e.what());
        std::exit(1);
    }
}
