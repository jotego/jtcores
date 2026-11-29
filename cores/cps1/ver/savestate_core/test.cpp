#include "Vtop.h"
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <vector>

namespace {
constexpr uint32_t work = 0x2c0000;
constexpr uint32_t sound = 0x380000;
constexpr uint32_t state_base = 0x07c00000;
constexpr uint32_t slot_size = 0x10000;
#ifdef CPS15_TEST
constexpr uint32_t state_words = 0x9a28;
#else
constexpr uint32_t state_words = 0x8e82;
#endif
struct Fixture {
    VerilatedContext context;
    Vtop top{&context};
    std::vector<uint16_t> mem = std::vector<uint16_t>(0x400000);
    std::vector<uint64_t> ddr = std::vector<uint64_t>(slot_size*4);
    unsigned long tick_count = 0;
    unsigned long rotated_during_snapshot = 0;
    uint8_t next_bank = 0, bank = 0, beat = 0, read_len = 0;
    uint32_t base = 0;
    int ddr_delay = 0;
    uint64_t ddr_response = 0;

    void tick() {
        top.clk = 0;
        top.pxl_cen = tick_count % 12 == 0;
        top.pxl2_cen = tick_count % 6 == 0;
        top.ba_ack = top.ba_rdy = top.ba_dst = top.ba_dok = 0;
        top.ddr_busy = tick_count % 11 < 3;
        top.ddr_ready = 0;
        top.eval();
        if (read_len) {
            top.ba_dst = beat == 0 ? 1 << bank : 0;
            top.ba_dok = 1 << bank;
            top.ba_rdy = beat + 1 == read_len ? 1 << bank : 0;
            top.data_read = bank == 0 ? mem.at(base + beat) : 0;
            if (++beat == read_len) read_len = 0;
        } else {
            for (int n=0; n<4; ++n) {
                auto candidate = (next_bank+n) & 3;
                if (top.ba_wr & (1 << candidate)) {
                    top.ba_ack = top.ba_rdy = 1 << candidate;
                    auto& value = mem.at(top.ba0_addr);
                    if (!(top.ba0_dsn & 1)) value = (value & 0xff00) | (top.ba0_din & 0xff);
                    if (!(top.ba0_dsn & 2)) value = (value & 0x00ff) | (top.ba0_din & 0xff00);
                    next_bank = (candidate+1) & 3;
                    break;
                }
                if (top.ba_rd & (1 << candidate)) {
                    const uint32_t addresses[] = {top.ba0_addr,top.ba1_addr,top.ba2_addr,top.ba3_addr};
                    top.ba_ack = 1 << candidate;
                    bank = candidate;
                    base = addresses[bank];
                    beat = 0;
                    read_len = bank == 1 ? 2 : 4;
                    next_bank = (candidate+1) & 3;
                    break;
                }
            }
        }
        if (ddr_delay && --ddr_delay == 0) {
            top.ddr_dout = ddr_response;
            top.ddr_ready = 1;
        }
        if (!top.ddr_busy && (top.ddr_rd || top.ddr_we)) {
            if (top.ddr_rd) {
                ddr_response = ddr.at(top.ddr_addr - state_base);
                ddr_delay = 4;
            } else if (top.ddr_addr >= state_base) {
                ddr.at(top.ddr_addr - state_base) = top.ddr_din;
            } else if (top.busy && top.ddr_din == 0x0000123400001234ULL) {
                ++rotated_during_snapshot;
            }
        }
        top.clk = 1;
        top.clk48 = tick_count++ & 1;
        top.eval();
    }
    template<class Pred> void until(Pred pred, const char* what, unsigned max = 26000000) {
        for (unsigned i=0; i<max; ++i) {
            if (pred()) return;
            tick();
        }
        std::fprintf(stderr,"Timeout %s cycle %lu phase %d word %05x DDR phase %d CPU %06x Z80 %04x WRAM %04x\n",
            what,tick_count,top.phase,top.ss_word_addr,top.ddr_phase,top.main_pc*2,top.z80_pc,mem[work+0x1800]);
        std::exit(1);
    }
    void request(bool load,unsigned slot) {
        top.slot = slot;
        top.load=load;
        top.save=!load;
        tick();
        top.save=top.load=0;
        until([&]{return top.busy;}, "accept", 100);
    }
    void request_pad(bool load, unsigned slot) {
        constexpr uint16_t modifier = 1u << 15, start = 1u << 10;
        for (unsigned n=0; n<4 && top.active_slot!=slot; ++n) {
            top.pad = modifier | 1; // Right
            tick();
            top.pad = modifier;
            tick();
        }
        check(top.active_slot == slot, "controller selected the requested save slot");
        top.pad = modifier | start | (load ? 8 : 4); // Up or Down
        tick();
        top.pad = 0;
        until([&]{return top.busy;}, "accept controller chord", 100);
    }
    void check(bool ok,const char* what) {
        if (!ok) {
            std::fprintf(stderr,"FAIL %s at cycle %lu phase %u WRAM %04x ZRAM %02x scroll %04x\n",
                what,tick_count,top.phase,mem[work+0x1800],top.z80_counter,top.scroll);
            std::exit(1);
        }
    }
    void write_ioctl(uint32_t address, uint8_t byte) {
        top.ioctl_addr=address;
        top.ioctl_dout=byte;
        top.ioctl_wr=1;
        tick();
        top.ioctl_wr=0;
        tick();
    }
#ifdef CPS15_TEST
    template<class Observe> uint64_t audio_trace(Observe observe) {
        constexpr unsigned trace_cycles = 20000;
        uint64_t trace=0;
        bool heard=false;
        for (unsigned i=0; i<trace_cycles; ++i) {
            if (top.dsp_sample) {
                trace = (trace * 1099511628211ULL) ^ (i*0x100000000ULL
                        + top.dsp_sample_l*0x10000ULL + top.dsp_sample_r);
                heard |= top.dsp_sample_l || top.dsp_sample_r;
            }
            tick();
            observe();
        }
        check(heard,"synthetic DSP generated nonzero audio samples");
        return trace;
    }
#endif
    void boot() {
        top.rst=1;
        top.ioctl_rom=1;
        for(int n=0;n<20;++n) tick();
        for(unsigned i=0;i<64;++i) {
#ifdef CPS15_TEST
            // Main, Z80, samples and graphics are provided by the SDRAM
            // model. Load the DSP firmware through the game's ROM port.
            // Encoded range starts for audio, samples, graphics and DSP.
            const uint8_t starts[] = {4,0,5,0,6,0,8,0};
            write_ioctl(i, i<8 ? starts[i] : 0);
#else
            write_ioctl(i,0);
#endif
        }
#ifdef CPS15_TEST
        std::ifstream firmware("test.bin",std::ios::binary);
        const std::vector<uint8_t> dsp{std::istreambuf_iterator<char>(firmware), {}};
        check(dsp.size()>=0x2000,"assembled synthetic DSP firmware");
        for(unsigned i=0;i<0x2000;++i) write_ioctl(0x2040+i,dsp[i^1]);
        for(unsigned i=0;i<10;++i) tick();
        top.ioctl_rom=0;
        top.ioctl_ram=1;
        for(unsigned i=0;i<128;++i) write_ioctl(i,0xa5^i);
        top.ioctl_ram=0;
#endif
        top.ioctl_rom=0;
        top.rst=0;
        until([&]{ return top.running && mem[work+0x1800] != 0 && top.scroll != 0 && top.z80_counter != 0; },"68000 and Z80 boot");
    }
    void run() {
        for (unsigned i=0;i<4;++i) ddr[i*slot_size] = 0xffffffff;
        mem[0]=0x00ff; mem[1]=0xf800; mem[3]=0x1000;
        const uint16_t m68k[] = {
            0x33fc,0,0x0080,0x0030, // release PPU reset
            0x7000, // moveq #0,d0
            0x5240, // loop: addq.w #1,d0
            0x33c0,0x00ff,0x3000, // write main RAM
            0x33c0,0x0090,0x0200, // write video RAM
            0x33c0,0x0080,0x010c, // write CPS-A scroll register
#ifdef CPS15_TEST
            0x13c0,0x00f1,0x8025, // write sound RAM at the Z80's $C012
            0x60e4 // branch to addq
#else
            0x60ea // branch to addq
#endif
        };
        std::copy(std::begin(m68k),std::end(m68k),mem.begin()+0x800);
        const uint8_t z80[] = {
#ifdef CPS15_TEST
            0x31,0xe0,0xcf, // LD SP,$CFE0
            0xed,0x56, // IM 1
            0x3e,0x83,0x32,0x03,0xd0, // select bank 3 and release DSP reset
            0x3e,0x07, // LD A,7
            0x3c,0x32,0x10,0xc0,0x18,0xfa // INC A; LD ($C010),A; JR loop
#else
            0x31,0xe0,0xd7, // LD SP,$D7E0
            0xed,0x56, // IM 1
            0x3e,0x28,0x32,0x00,0xf0, // select FM register
            0x3e,0x3a,0x32,0x01,0xf0, // write FM data
            0x3e,0x07, // LD A,7
            0x3c,0x32,0x10,0xd0,0x18,0xfa // INC A; LD ($D010),A; JR loop
#endif
        };
        for (unsigned i=0;i<sizeof(z80);++i) mem[sound+i/2] |= uint16_t(z80[i]) << (8*(i%2));
        boot();
        std::array<uint16_t,4> expected_work{}, expected_scroll{}, expected_video{};
        std::array<uint8_t,4> expected_sound{};
#ifdef CPS15_TEST
        std::array<uint64_t,4> expected_audio{};
#endif
        const unsigned slots[] = {0,1,2,3};
        const auto word = [&](unsigned i,unsigned addr){return uint16_t(ddr[slot_size*i+2+addr/4] >> (16*(addr%4)));};
        for (auto i : slots) {
            if (i==0) request_pad(false,i);
            else request(false,i);
#ifdef CPS15_TEST
            until([&]{return top.phase==9;},"save release");
            expected_audio[i]=audio_trace([]{});
#endif
            until([&]{return !top.busy;},"save");
            check(ddr[slot_size*i] == uint64_t(state_words+2)*2<<32,"slot published valid image");
            expected_work[i]=word(i,0x1800);
            expected_scroll[i]=word(i,0x22026);
            expected_sound[i]=word(i,0x23010);
            expected_video[i]=word(i,0x08100);
            check(expected_work[i] != 0 && expected_scroll[i] != 0,"saved the game's modified RAM and MMR");
            check(expected_video[i] != 0,"saved modified VRAM");
#ifdef CPS15_TEST
            check(word(i,0x25002) == 3,"saved Z80 bank and DSP reset");
            const auto shared_word=word(i,0x23012);
            check(shared_word == uint8_t(expected_work[i]) || shared_word == uint8_t(expected_work[i]-1),
                "saved RAM shared by both CPUs");
            check(word(i,0x26000) != 0,"saved active DSP RAM");
            for(unsigned n=0;n<128;++n)
                check(word(i,0x21a00+n) == (0xa5^n),"saved entire 128-byte EEPROM");
#else
            check(word(i,0x23828) == 0x13a,"saved FM shadow");
#endif
            std::printf("Saved slot %u at cycle %lu, work=%04x, scroll=%04x, z80=%02x\n",
                i+1,tick_count,expected_work[i],expected_scroll[i],expected_sound[i]);
        }
        const auto restore = [&](unsigned i, bool pad = false) {
#ifdef CPS15_TEST
            top.ioctl_ram=1;
            for(unsigned n=0;n<128;++n) write_ioctl(n,0x5a^n);
            top.ioctl_ram=0;
#endif
            if (pad) request_pad(true,i);
            else request(true,i);
            until([&]{return top.replay;},"start sound replay");
            check(mem[work+0x1800]==expected_work[i],"restored work RAM");
            check(top.scroll==expected_scroll[i],"restored PPU register");
            check(top.z80_counter==expected_sound[i],"restored Z80 RAM");
            check(top.vram_word==expected_video[i],"restored video RAM");
#ifdef CPS15_TEST
            check(top.main_to_z80==word(i,0x23012),"restored shared sound RAM");
            check(top.dsp_word==word(i,0x26000),"restored active DSP RAM");
            check(top.dsp_pc==word(i,0x26810),"restored live DSP program counter");
            top.ioctl_ram=1;
            for(unsigned n=0;n<128;++n) {
                top.ioctl_addr=n;
                tick();
                tick();
                check(top.nvram_byte==(0xa5^n),"restored entire EEPROM");
            }
            top.ioctl_ram=0;
#endif
            bool main_continued = false, sound_continued = false;
            const auto resumed = [&]{
                if (!main_continued && mem[work+0x1800] != expected_work[i]) {
                    check(mem[work+0x1800] == uint16_t(expected_work[i]+1), "68000 continued from its saved counter");
                    main_continued = true;
                }
                if (!sound_continued && top.z80_counter != expected_sound[i]) {
                    check(top.z80_counter == uint8_t(expected_sound[i]+1), "Z80 continued from its saved counter");
                    sound_continued = true;
                }
                return !top.busy && main_continued && sound_continued;
            };
#ifdef CPS15_TEST
            until([&]{return top.phase==9;},"DSP resume");
            check(audio_trace(resumed)==expected_audio[i],"restored consecutive DSP audio samples and phase");
#endif
            until(resumed,"resumed both CPUs");
            std::printf("Loaded slot %u and resumed both CPUs at cycle %lu\n", i+1,tick_count);
        };
        restore(3);
        restore(0, true);
        for (unsigned i : {2,1}) restore(i);
        top.turbo = 1;
        boot();
        restore(1);
        check(rotated_during_snapshot != 0,"rotation shared the DDR port during snapshots");
#ifdef CPS15_TEST
        std::puts("PASS CPS1.5 four-slot full game simulation with QSound");
#else
        std::puts("PASS CPS1 four-slot full game simulation");
#endif
    }
};
}
int main() { Fixture test; test.run(); }
