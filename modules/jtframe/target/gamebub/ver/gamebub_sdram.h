// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>

// W9825G6KH-6 CL2. Count memory clocks, avoiding the rounding of the
// simulator's period in ps at the 66.67 MHz tRP/tRCD boundary.
class WinbondTiming {
    // cfgstr omits the nominal 48/96 MHz values from defmacros.h.
#ifdef _JTFRAME_MCLK
    static constexpr uint64_t hz = _JTFRAME_MCLK;
#elif defined(_JTFRAME_SDRAM96)
    static constexpr uint64_t hz = 96000000;
#else
    static constexpr uint64_t hz = 48000000;
#endif

    static constexpr uint64_t clocks(uint64_t ns) {
        return (ns * hz + 999999999) / 1000000000;
    }

    struct Bank {
        uint64_t activate = 0, access = 0, precharge = 0, opened = 0;
    } banks[4];
    uint64_t command = 0, activate = 0, refresh = 0;
    unsigned burst = 0;

    void close(Bank& b, uint64_t now) {
        if( now < b.precharge ) throw "W9825G6KH: tRAS or tWR violation";
        if( b.opened && now - b.opened > hz / 10000 )
            throw "W9825G6KH: row open longer than 100 us";
        b.opened = 0;
        uint64_t ready = now + clocks(15);
        b.activate = std::max(b.activate, ready);
        refresh = std::max(refresh, ready);
    }

public:
    void check(const SDRAMPins& pins, uint64_t now) {
        static_assert(hz <= 133333333, "W9825G6KH: CL2 needs tCK >= 7.5 ns");
        if( now < command ) throw "W9825G6KH: tRFC or tMRD violation";
        Bank& b = banks[pins.ba & 3];
        bool a10 = pins.a & 0x400;
        if( !pins.nras && !pins.ncas ) {
            if( now < refresh ) throw "W9825G6KH: tRP before REF or MRS";
            if( pins.nwe ) {
                command = now + clocks(60);
            } else {
                if( pins.a != 0x221 && pins.a != 0x222 )
                    throw "W9825G6KH: expected CL2, BL2/4, single writes";
                burst = 1u << (pins.a & 7);
                command = now + 2;
            }
        } else if( !pins.nras && !pins.nwe ) {
            if( a10 ) {
                for( auto& bank : banks ) close(bank, now);
            } else {
                close(b, now);
            }
        } else if( !pins.nras ) {
            if( !burst ) throw "W9825G6KH: ACT before MRS";
            if( now < activate ) throw "W9825G6KH: tRRD violation";
            if( now < b.activate ) throw "W9825G6KH: tRC or tRP violation";
            activate = now + 2;
            b.opened = now;
            b.activate = now + clocks(60);
            b.access = now + clocks(15);
            b.precharge = now + clocks(42);
        } else if( !pins.ncas ) {
            if( now < b.access ) throw "W9825G6KH: tRCD violation";
            if( !pins.nwe ) b.precharge = std::max(b.precharge, now + 2);
            if( a10 ) close(b, std::max(b.precharge, now + (pins.nwe ? burst : 2)));
        }
    }
};

// Two independent 4-bank x16 devices share DQ. Only bank files and cabinet
// writes use logical addresses. In-game commands come straight from the RTL.
class GamebubSDRAM {
    SDRAMModel chips[2];
    WinbondTiming timing[2];
    uint64_t cycle = 0;
    bool powered = false;
    int bank_bytes;
    SDRAMOutputs pending[2]{};

    // The harness updates DQ at the falling edge after decoding each
    // registered command. The shifted path samples the first CL2 beat on
    // rising edge 2. The fast input stage delivers it on rising edge 3.
#if defined(_JTFRAME_SDRAM96) || !(_JTFRAME_SHIFT ^ _JTFRAME_180SHIFT)
    static constexpr int delay = 2;
#else
    static constexpr int delay = 1;
#endif

#ifndef _GAMEBUB_SDRAM_MIRROR
    static int physical_bank(int bank, int word) {
        return ((bank & 1) << 1) | ((word >> 9) & 1);
    }

    static int physical_word(int word) {
        return ((word >> 10) << 9) | (word & 511);
    }
#endif

public:
    GamebubSDRAM(int colw, bool verbose)
        : chips{SDRAMModel(9, verbose, true), SDRAMModel(9, verbose, true)},
          bank_bytes(0x4000 << colw) {}

    int bank_byte_len() const { return bank_bytes; }

    uint16_t read_word(int bank, int word) const {
#ifdef _GAMEBUB_SDRAM_MIRROR
        return chips[0].read_word(bank, word);
#else
        return chips[bank >> 1].read_word(physical_bank(bank, word), physical_word(word));
#endif
    }

    void write_word(int bank, int word, uint16_t value) {
#ifdef _GAMEBUB_SDRAM_MIRROR
        // Fast preload initializes both images. Only chip 0 is visible
        // at RAM addresses. Subsequent bus writes follow the RTL CS pins.
        for( auto& chip : chips ) chip.write_word(bank, word, value);
#else
        chips[bank >> 1].write_word(physical_bank(bank, word), physical_word(word), value);
#endif
    }

    void load_bank_bytes(int bank, const uint8_t* data, size_t len, bool swap) {
        len = std::min(len, static_cast<size_t>(bank_bytes));
        for( size_t i = 0; i + 1 < len; i += 2 )
            write_word(bank, i >> 1, data[i + swap] | (data[i + !swap] << 8));
    }

    void dump_bank_bytes(int bank, uint8_t* data, size_t len, bool swap) const {
        len = std::min(len, static_cast<size_t>(bank_bytes));
        for( size_t i = 0; i + 1 < len; i += 2 ) {
            uint16_t word = read_word(bank, i >> 1);
            data[i + swap] = word;
            data[i + !swap] = word >> 8;
        }
    }

    SDRAMOutputs tick(SDRAMPins pins, uint64_t time_ps) {
        ++cycle;
        // Ignore zero-initialized Verilator outputs ahead of reset. The
        // first real command is PRECHARGE ALL on both chips.
        if( !powered ) {
            if( pins.ncs || pins.nras || !pins.ncas || pins.nwe || !(pins.a & 0x400) ) return {};
            powered = true;
        }
        if( pins.cke && !(pins.nras && pins.ncas && pins.nwe) ) {
            if( !(pins.ncs & 1) ) timing[0].check(pins, cycle);
            if( !(pins.ncs & 2) ) timing[1].check(pins, cycle);
        }
        // A new READ may start while the preceding burst is still on DQ.
        // Delay the beats after issue so the next command cannot cancel them.
        auto out = pending[0];
        pending[0] = pending[1];
        uint8_t cs = pins.ncs;
        pins.ncs = cs & 1;
        auto a = chips[0].tick(pins, time_ps);
        pins.ncs = (cs >> 1) & 1;
        auto b = chips[1].tick(pins, time_ps);
        if( a.dq_drive && b.dq_drive )
            throw "ERROR: both Game Bub SDRAMs drive DQ";
        if( out.dq_drive && cs != 3 && pins.cke && pins.nras && !pins.ncas && !pins.nwe )
            throw "ERROR: Game Bub write overlaps SDRAM read data";
        pending[delay-1] = a.dq_drive ? a : b;
        return out;
    }
};
