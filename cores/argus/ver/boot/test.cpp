/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

#include "Vboot.h"
#include <array>
#include <bitset>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

constexpr unsigned line = 384 * 2, frame = line * 292;
constexpr unsigned bytes = 96 * 5;

static void require(bool valid, const char* message) {
    if (!valid) throw std::runtime_error(message);
}

#ifdef ARGUS_OBJECTS
#include "objects.h"
#endif

#ifdef ARGUS_VIDEO
#include "video.h"
#endif

class TileUsage {
    const unsigned patterns;
    std::bitset<2048> written;
    std::bitset<256> codes, attrs;
    std::array<unsigned, 8> ones{};
    unsigned writes = 0, samples = 0, paired = 0;
    unsigned palette_diff = 0, flip_diff = 0;
    uint8_t any_high = 0, any_low = 0;
    std::vector<uint8_t> coverage;
    uint64_t opaque = 0, other_palette = 0, mirrored = 0;

public:
    explicit TileUsage(unsigned patterns): patterns(patterns) {}

    void load(std::istream& input) {
        coverage.resize(4 * patterns);
        input.read(reinterpret_cast<char*>(coverage.data()), coverage.size());
        require(input.good(), "Short layer coverage table");
    }

    void write(unsigned addr, uint8_t data) {
        if (addr & 1) {
            any_high |= data;
            any_low |= ~data;
        }
        written.set(addr & 2047);
        ++writes;
    }

    void sample(const uint8_t* data, bool flip) {
        for (unsigned i = 0; i < 2048; i += 2) {
            if (!written[i] || !written[i+1]) continue;
            const auto code = data[i], attr = data[i+1];
            codes.set(code);
            attrs.set(attr);
            ++samples;
            for (unsigned bit = 0; bit < 8; ++bit) ones[bit] += (attr >> bit) & 1;
            const unsigned next = (i + (flip ? 1984 : 64)) & 2047;
            if (!written[next]) continue;
            ++paired;
            const auto diff = data[next] ^ attr;
            if (diff & 15) ++palette_diff;
            if (diff & 16) ++flip_diff;
            if (coverage.empty()) continue;
            const unsigned id = (code | ((attr & 64) << 2)) & (patterns - 1);
            const uint8_t* counts = coverage.data() + 4 * id;
            const unsigned ink = counts[0] + 256 * counts[1];
            opaque += ink;
            if (diff & 15) other_palette += ink;
            if (diff & 16) mirrored += counts[2] + 256 * counts[3];
        }
    }

    void report(const char* role) const {
        std::cout << role << " writes=" << writes << " bytes=" << written.count()
            << " codes=" << codes.count() << " attrs=" << attrs.count()
            << " cell-frames=" << samples << " D0..7=";
        for (auto count: ones) std::cout << " " << count;
        std::cout << " written-high=" << std::bitset<8>(any_high) << " written-low=" << std::bitset<8>(any_low)
            << " next-column=" << paired << " palette-diff=" << palette_diff << " flip-diff=" << flip_diff;
        if (!coverage.empty()) std::cout << " paired-opaque=" << opaque << " other-palette=" << other_palette << " mirror-delta=" << mirrored;
        std::cout << std::endl;
    }
};

class MapCheck {
    static constexpr unsigned size = 0x30000 + (1 << 25);
    std::vector<uint8_t> data;
    std::bitset<256> palette, offsets, pages;
    std::bitset<512> heights;
    uint64_t marked = 0, changed = 0;
    unsigned writes[4]{};
    uint8_t scroll[4]{}, bus_data = 0;
    unsigned port = 0;
    bool writing = false, writing_control = false, pending_flip = false, flip = false;
    unsigned control_writes = 0, dip_reads = 0, applied = 0;
    uint64_t flipped_pixels = 0;
    uint64_t settle = 64, compared = 0, skipped = 0;
    unsigned x = 0, y = 0, expected = 0;
    bool valid = false;
public:
    void load(const char* name, TileUsage (&usage)[2]) {
        data.resize(size);
        std::ifstream input(name, std::ios::binary);
        input.read(reinterpret_cast<char*>(data.data()), size);
        require(input.good(), "Short map reference");
        if (input.peek() != EOF) {
            usage[0].load(input);
            usage[1].load(input);
            require(input.peek() == EOF, "Bad layer reference size");
        }
    }

    void before(Vboot& b, uint64_t tick) {
        const bool control = !b.rst && b.write && (b.addr & 0xff03) == 0xc201;
        const bool reverse = b.follow_cpu ? flip : b.force_flip;
        if (!b.rst) require(b.map_flip == reverse, "Unexpected map direction");
        if (b.read && (b.addr & 0xff07) == 0xc003) {
            require(b.din == b.dsw1, "Screen DIP readback");
            ++dip_reads;
        }
        if (writing_control && !control) {
            ++control_writes;
            if (dip_reads && b.follow_cpu) {
                require(pending_flip == !(b.dsw1 & 1), "Program did not apply the screen DIP");
                ++applied;
            }
            if (b.follow_cpu && flip != pending_flip) settle = tick + 65;
            flip = pending_flip;
        }
        if (control) pending_flip = b.dout & 0x80;
        writing_control = control;
        const bool selected = !b.rst && b.write && (b.addr & 0xff18) == 0xc300;
        if (writing && (!selected || (b.addr & 3) != port)) {
            scroll[port] = bus_data;
            ++writes[port];
            settle = tick + 64;
        }
        writing = selected;
        if (selected) {
            require(b.video_cs, "Missing scroll chip select");
            port = b.addr & 3;
            bus_data = b.dout;
        }
        valid = false;
        if (!b.pxl_cen || b.rst) return;
        b.index_byte = data[b.index_addr];
        b.tile_data  = data[0x8000 + b.desc_addr];
        b.gfx_data   = data[0x10000 + b.gfx_addr];
        bool wrapped = b.h < 139;
        if (!wrapped && b.h < 267) return;
        if (tick < settle) {
            ++skipped;
            return;
        }
        if (reverse) ++flipped_pixels;
        const unsigned sx = scroll[0] + 256 * scroll[1];
        const unsigned sy = scroll[2] + 256 * (scroll[3] & 1);
        const unsigned column = b.h + (wrapped ? 384 : 0) - 11;
        const unsigned row = (wrapped ? (b.v == 220 ? 511 : b.v - 1) : b.v) & 255;
        x = (sx + (reverse ? 511 - column : column - 256)) & 65535;
        y = (sy + (reverse ? 255 - row : row)) & 511;
        expected = data[0x30000 + y * 65536 + x];
        const unsigned high = (x >> 4) * 8 + (y >> 7) * 2 + 1;
        if (data[high] & 128) {
            ++marked;
            if (data[0x30000 + (y ^ 127) * 65536 + x] != expected) ++changed;
        }
        offsets.set(sx & 255);
        pages.set(sx >> 8);
        heights.set(sy);
        valid = true;
    }

    void after(const Vboot& b) {
        if (!valid) return;
        if (b.pal_addr != expected) {
            std::cerr << "map X=" << x << " Y=" << y << " got=" << unsigned(b.pal_addr)
                      << " expected=" << expected << std::endl;
            throw std::runtime_error("Background map mismatch");
        }
        ++compared;
        palette.set(b.pal_addr);
    }

    void report(unsigned frames, bool check_writes, bool check_dip, const Vboot& b) const {
        if (b.follow_cpu) {
            std::cout << "C201 writes=" << control_writes << " after DIP=" << applied << " reversed pixels=" << flipped_pixels << std::endl;
            if (check_dip) {
                require(applied, "Missing DIP read followed by a C201 write");
                require((flipped_pixels != 0) == flip, "No coverage of the selected scan direction");
            }
        }
        std::cout << "map pixels=" << compared << " settling=" << skipped << " indices=" << palette.count()
                  << " X low/high=" << offsets.count() << "/" << pages.count() << " Y=" << heights.count()
                  << " D7 pixels=" << marked << " changed=" << changed << " writes=" << writes[0] << "/" << writes[1]
                  << "/" << writes[2] << "/" << writes[3] << std::endl;
        require(compared + skipped == uint64_t(frames) * 292 * 256, "Map sample count");
        require(compared > skipped && palette.count() > 1, "No map coverage");
        if (check_writes) for (auto count : writes) require(count, "Missing scroll write");
    }
};

int main(int argc, char** argv) {
    const bool check_map = argc == 7;
    if (argc != 5 && !check_map) {
        std::cerr << "usage: Vboot program.bin MHz frames play|idle|quiet|dma|reverse|wait|paced|blocked [map.bin --map|--map-flip|--map-dip|--map-dip-flip]\n";
        return 2;
    }
    const unsigned mhz = std::stoul(argv[2]), frames = std::stoul(argv[3]);
    const std::string mode = argv[4];
    const bool dma = mode == "dma", quiet = mode == "quiet", reverse = mode == "reverse";
    const bool paced = mode == "paced", blocked = mode == "blocked";
    const bool play = mode == "play" || dma || reverse || mode == "wait" || paced;
    require((play || mode == "idle" || quiet || blocked) && mhz > 0 && mhz <= 6 && frames > 0, "Invalid stimulus");
    std::array<uint8_t, 0x20000> eprom{};
    std::array<uint8_t, 8192> video{}, ram{};
    std::bitset<1536> cleared;
    std::ifstream input(argv[1], std::ios::binary);
    input.read(reinterpret_cast<char*>(eprom.data()), eprom.size());
    require(input && input.peek() == EOF, "Bad program size");
    Vboot b;
#ifdef ARGUS_OBJECTS
    require(dma && frames > 1, "Object scan requires dma and two or more frames");
    ObjectCheck obj;
#endif
    const auto selection = std::getenv("ARGUS_CLEAR_V");
    const std::string setting = selection ? selection : "496";
    require(setting == "495" || setting == "496" || setting == "498" || setting == "502" || setting == "506" || setting == "510", "Invalid ARGUS_CLEAR_V");
    const unsigned clear_v = std::stoul(setting);
#ifdef ARGUS_OBJECTS
    require(clear_v == 496, "Object scan models the V496 clear sequence");
#endif
    const unsigned clear_tick = (clear_v - 220) * line;
    b.clear_v = clear_v;
#ifdef ARGUS_VIDEO
    require(check_map, "Video requires the map ROMs");
    VideoCheck display;
#endif
    MapCheck map;
    TileUsage usage[2]{TileUsage(512), TileUsage(256)};
    const std::string scan = check_map ? argv[6] : "";
    b.follow_cpu = scan == "--map-dip" || scan == "--map-dip-flip";
    b.force_flip = scan == "--map-flip";
    b.dsw1 = scan == "--map-dip-flip" ? 0xce : 0xcf;
    if (check_map) {
        require(b.follow_cpu || b.force_flip || scan == "--map", "Invalid map mode");
        map.load(argv[5], usage);
    }
    b.enable_irq = !quiet;
    b.invert_phase = reverse;
    b.wait_n = 1;
    unsigned frac = 0, fetches = 0, cf = 0, d7 = 0, bank_writes = 0, sound = 0;
    unsigned system = 0, player = 0, tiles = 0, objects = 0, active = 0, reads = 0;
    uint64_t first_byte = 0;
    unsigned transfers = 0, grants = 0, slot = 0, stalls = 0, bank_mask = 0;
    unsigned held_addr = 0, held_cycles = 0, cpu_edges = 0, low_wait = 0;
    bool releasing = false;
    unsigned first_cf = 0, first_d7 = 0, wait_left = 0, late = 0, requests = 0;
    bool int_n_l = true;
    bool ack_l = false, wr_l = false, rd_l = false, granted = false;
    const uint64_t end = 48 + uint64_t(frames) * frame;
    for (uint64_t t = 0; t < end || (dma && (!b.busak_n || !b.busrq_n)); ++t) {
        require(t < end + 4 * line, "DMA did not release across frame wrap");
        b.rst = t < 48;
        const uint64_t tick = b.rst ? 0 : t - 48;
        const unsigned f = tick / frame;
        b.pxl_cen = tick & 1;
        frac += mhz;
        b.cen = frac >= 12;
        if (b.cen) frac -= 12;
        b.sys = play && f >= 100 && f < 104 ? 0x7f : play && f >= 120 && f < 124 ? 0xfe : 0xff;
        b.joy1 = play && f >= 180 && f < 230 ? 0xef : 0xff;
        b.start = dma && !b.rst && tick % frame == clear_tick;
        if (b.start) {
            require(b.busrq_n && b.busak_n, "Previous DMA has not released the bus");
            slot = 0;
        }
        b.clk = 0;
        b.eval();
        if (!b.rst) {
            const auto beam = tick % frame;
            require(b.v_clear_n == (beam < clear_tick || beam >= clear_tick + line), "IC112A clear width or phase");
        }
        if (b.rom_cs) b.rom_data = eprom[b.rom_addr];
        if (b.video_cs) b.video_data = video[b.addr & 8191];
        if (b.read || b.ack) b.eval();
        if (!b.rst && !b.busak_n && !b.busrq_n) {
            if (!granted) {
                ++grants;
                granted = true;
            }
        }
        if (b.list_we) {
            if (!slot) first_byte = tick;
            require(tick == first_byte + slot * 4, "DMA missed object clock");
            require(granted && b.dma_addr == 0x120b + 16 * (slot / 5) + slot % 5, "DMA source address");
            require(b.list_addr == 0x103 + 8 * (slot / 5) + slot % 5, "DMA list address");
            if (cleared.all()) require(b.ram_dout == ram[b.dma_addr], "DMA byte differs from CPU write history");
            ++transfers;
            if (++slot == bytes) granted = false;
        }
        if (!b.rst && !b.int_n && int_n_l) {
            require(b.v == 384 || b.v == 220, "Interrupt edge out of phase");
            ++requests;
        }
        int_n_l = b.int_n;
        if (!b.rst && b.ack && !ack_l) {
            if (b.v != 384 && b.v != 220) ++late;
            const bool d7_active = reverse ? b.v >= 384 : b.v < 256;
            require(b.din == (d7_active ? 0xd7 : 0xcf), "Wrong live interrupt vector");
            if (b.din == 0xcf && !cf++) first_cf = b.v;
            if (b.din == 0xd7 && !d7++) first_d7 = b.v;
        }
        if (wait_left || releasing) {
            require(b.read && b.addr == held_addr, "CPU left a stretched read");
            if (wait_left && b.cen && b.sampled_wait_n) ++held_cycles;
            if (releasing && b.cen) releasing = false;
        }
        if (!b.rst && b.read && !rd_l) {
            const unsigned a = b.addr;
            if (b.fetch) {
                require(fetches || a == 0, "Reset vector");
                ++fetches;
            }
            if (a < 0xc000) {
                require(b.rom_cs && b.rom_addr == (a < 0x8000 ? a : a + 0x4000 * b.bank), "ROM map");
                require(b.din == eprom[b.rom_addr], "EPROM read");
                if (a >= 0x8000) bank_mask |= 1u << b.bank;
            }
            if (a == 0xc000) ++system;
            if (a == 0xc001) ++player;
            if (a >= 0xe000) {
                require(b.din == ram[a & 8191], "Work RAM read");
                ++reads;
            }
            if (mode == "wait" && (b.video_cs || a == 0xc000)) {
                held_addr = a;
                wait_left = 3;
                ++stalls;
            }
        }
        b.wait_n = wait_left == 0 && !blocked && !(paced && cpu_edges % 3 == 1);
        if (!b.rst && b.cen) {
            ++cpu_edges;
            if (!b.wait_n || !b.sampled_wait_n) ++low_wait;
        }
        if (wait_left && b.cen && b.sampled_wait_n && --wait_left == 0) releasing = true;
#ifdef ARGUS_OBJECTS
        obj.before(b, ram, tick);
#endif
#ifdef ARGUS_VIDEO
        display.before(b, video, tick, obj);
#endif
        if (!b.rst && b.write && !wr_l) {
            const unsigned a = b.addr;
            if (b.bank_cs) ++bank_writes;
            if (b.snd_cs) ++sound;
            if (b.video_cs) {
                video[a & 8191] = b.dout;
                if (check_map && (a & 0xf000) == 0xd000) usage[(a >> 11) & 1].write(a, b.dout);
                ++tiles;
            }
            if (a >= 0xe000) ram[a & 8191] = b.dout;
            if (a >= 0xf200 && a < 0xf800) {
                ++objects;
                if (!b.dout) cleared.set(a - 0xf200);
                if (f >= 150 && (a & 15) >= 11) ++active;
            }
        }
        if (check_map && t < end) map.before(b, tick);
        ack_l = b.ack;
        rd_l = b.read;
        wr_l = b.write;
        b.clk = 1;
        b.eval();
        if (check_map && t < end) {
#ifdef ARGUS_VIDEO
            display.after(b);
#endif
            map.after(b);
            if (!b.rst && tick % frame == frame - 1) {
                usage[0].sample(video.data() + 0x1000, b.map_flip);
                usage[1].sample(video.data() + 0x1800, b.map_flip);
            }
        }
    }
    b.final();
#ifdef ARGUS_VIDEO
    display.report(frames);
#endif
#ifdef ARGUS_OBJECTS
    obj.report(frames);
#endif
    if (check_map) {
        map.report(frames, frames >= 270 && play, frames >= 120 && !blocked && !quiet, b);
        usage[0].report("D000");
        usage[1].report("D800");
    }
    std::cout << mode << " clear-V=" << clear_v << " MHz=" << mhz << " frames=" << frames << " M1=" << fetches
        << " CF=" << cf << " D7=" << d7 << " first-V=" << first_cf << "/" << first_d7
        << " requests=" << requests << " late=" << late << " banks=" << bank_writes << " mask=" << bank_mask << " sound=" << sound
        << " sys=" << system << " P1=" << player << " video=" << tiles << " RAMreads=" << reads
        << " clear=" << cleared.count() << " obj=" << objects << " lateBF=" << active
        << " grants=" << grants << " bytes=" << transfers << " stalls=" << stalls << " held=" << held_cycles << " wait_edges=" << low_wait << std::endl;
    require(fetches > 0, "No fetch");
    if (blocked) {
        require(fetches == 1 && !bank_writes && !system && !objects, "Stuck WAIT control escaped reset fetch");
        return 0;
    }
    if (quiet) require(!cf && !d7 && !player, "Control with IRQ disabled");
    if (dma) require(grants == frames && transfers == frames * bytes && b.busak_n, "Incomplete DMA");
    if (frames >= 150 && !quiet) {
        require(low_wait && cleared.all() && cf && d7 && system && tiles && bank_writes && reads, "Incomplete startup");
        require(requests >= cf + d7 && requests <= cf + d7 + 1 && requests > frames, "Missing interrupt requests");
        if (mode == "wait") require(stalls && held_cycles == 3 * stalls, "Missing wait states");
    }
    if (frames == 270 && mhz == 4 && mode == "idle") require(!player, "Unexpected P1 activity in idle control");
    if (frames >= 270 && play) require(player && active && sound && (bank_mask & 0x38), "No response after coin and start");
}
