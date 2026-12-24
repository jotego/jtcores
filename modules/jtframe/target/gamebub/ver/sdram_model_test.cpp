// SPDX-License-Identifier: GPL-3.0-or-later
#include "sdram.h"
#include <cassert>
#include <cstdio>

enum Command { MRS, REF, PRE, ACT, WR, RD, STOP, NOP };

int main() {
#ifdef _JTFRAME_SDRAM96
    constexpr int delay = 2;
#else
    constexpr int delay = 1;
#endif
#ifdef _JTFRAME_MCLK
    constexpr int rcd = _JTFRAME_MCLK > 66666666 ? 2 : 1;
#else
    constexpr int rcd = delay;
#endif
#ifdef _GAMEBUB_SDRAM_MIRROR
    constexpr int colw = 9, first_bank = 1, first_row = 1;
#else
    constexpr int colw = 10, first_bank = 3, first_row = 0;
#endif
    GamebubSDRAM ram(colw, false);
    uint64_t now = 0;
    auto tick = [&](Command cmd = NOP, int cs = 3, int ba = 0, int addr = 0,
                    int data = 0, int dqm = 0) {
        SDRAMPins p;
        p.ncs = cs;
        p.nras = cmd & 4;
        p.ncas = cmd & 2;
        p.nwe = cmd & 1;
        p.ba = ba;
        p.a = addr;
        p.din = data;
        p.dqm = dqm;
        return ram.tick(p, ++now * 10000);
    };
    auto idle = [&](int n) { while( n-- ) assert(!tick().dq_drive); };
    auto expect = [](SDRAMOutputs out, int word) {
        assert(out.dq_drive && out.dq == word);
    };
    constexpr int both = 0, chip0 = 2, chip1 = 1, all = 0x400;
    tick(PRE, both, 0, all);
    idle(rcd - 1);
    tick(REF, both);
    idle(7);
    tick(MRS, chip0, 0, 0x221);
    tick(MRS, chip1, 0, 0x222);
    idle(1);

    // Bank files cross the 1 KiB boundary. A pin write checks the physical
    // bank independently of the mapping used to load and dump the image.
    uint8_t src[1028]{}, dst[1028]{};
    src[1024] = 0x12;
    src[1025] = 0x34;
    src[1027] = 0x56;
    ram.load_bank_bytes(1, src, sizeof src, true);
    tick(ACT, chip0, first_bank, first_row);
    idle(rcd - 1);
    tick(WR, chip0, first_bank, 0, 0xabcd, 1);
    ram.dump_bank_bytes(1, dst, sizeof dst, true);
    assert(dst[1024] == 0xab && dst[1025] == 0x34);
    assert(ram.read_word(0, 512) == 0 && ram.read_word(3, 512) == 0);

    // Issue another READ before the first burst has left the DQ pipeline.
    idle(3);
    tick(RD, chip0, first_bank);
    idle(delay - 1);
    expect(tick(), 0xab34);
    expect(tick(RD, chip0, first_bank, all), 0x56);
    idle(delay - 1);
    expect(tick(), 0xab34);
    expect(tick(), 0x56);
    idle(4);
    for( int i = 0; i < 4; ++i ) ram.write_word(3, ram.bank_byte_len()/2-4+i, 0xf0+i);
    tick(ACT, chip1, 3, 8191);
    idle(rcd - 1);
    tick(RD, chip1, 3, 510);
    idle(delay - 1);
    for( int word : {0xf2, 0xf3, 0xf0, 0xf1} ) expect(tick(), word);
    tick(PRE, both, 0, all);
    idle(rcd - 1);
    tick(REF, both);
    idle(7);

    // At 66,666,667 Hz one clock is just short of 15 ns.
    tick(ACT, chip0);
    bool rejected = false;
    try { tick(RD, chip0); } catch( const char* ) { rejected = true; }
    assert(rejected == (rcd == 2));
    std::printf("PASS Game Bub model delay=%d tRCD=%d\n", delay, rcd);
}
