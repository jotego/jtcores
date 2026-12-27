/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

class VideoCheck {
    const char* capture = std::getenv("ARGUS_CAPTURE");
    std::array<uint8_t,224*256*3> rgb{};
    const unsigned capture_step = std::getenv("ARGUS_CAPTURE_ALL") ? 1 : 30;
    unsigned pixel = 0, scan = 0;
    using Memory = std::array<uint8_t,8192>;
    std::array<uint8_t,16384> chars;
    std::array<uint8_t,32768> tiles;
    unsigned scroll[5]{};
    unsigned obj_word = 0, back_word = 0;
    unsigned prior_vl = 0, prior_text = 0, prior_tile = 0;
    bool prior_enable = false, sample = false, check = false, enabled = false;
    bool flip = false;
    unsigned expected = 0;
    std::bitset<4096> colors;
    uint64_t checked = 0, settling = 0, settle_until = 0, output = 0, uncertain = 0;
    uint64_t bg0 = 0, bg1 = 0, text = 0, objects = 0, blends = 0, alternate = 0, overflows = 0;
    uint64_t nonblank = 0, reads = 0, first_output = 0;
    unsigned last_undriven = 0, max_diff = 0, max_frame = 0;
    bool reading = false, refresh = true;
    struct Sample {
        unsigned position, version, back, bank, vl, dac;
    };
    std::vector<Sample> samples;
    std::vector<std::array<uint16_t,128>> palettes;
    int position = -1;
    uint64_t end_diff = 0, end_frames = 0, replayed = 0;

    static unsigned color(const Memory& ram, unsigned i) {
        return (ram[0x400+i] << 8) | ram[0x480+i];
    }

    void replay(const ObjectCheck& objects, unsigned scan) {
        unsigned changed = 0;
        for (const auto& pixel : samples) {
            unsigned vl = objects.end_pixel(pixel.position);
            if (vl == pixel.vl) continue;
            bool use = pixel.bank == 0 || (pixel.bank == 1 && !(vl & 128));
            unsigned word = palettes.at(pixel.version)[vl & 127];
            uint64_t ignored = 0;
            changed += mix(pixel.back, word, use, (vl & 15) != 15, ignored) != pixel.dac;
        }
        if (changed > max_diff) {
            max_diff = changed;
            max_frame = scan;
        }
        end_diff += changed;
        end_frames += changed != 0;
        replayed += samples.size();
        samples.clear();
        palettes.clear();
        refresh = true;
    }

    template<size_t N>
    static void load(const char* name, std::array<uint8_t,N>& rom) {
        std::ifstream input(name, std::ios::binary);
        input.read(reinterpret_cast<char*>(rom.data()), N);
        require(input && input.peek() == EOF, "Bad video ROM size");
    }

    unsigned layer(const Memory& ram, bool tile, int x, int y) const {
        int side = tile ? 16 : 8;
        int base = (tile ? 0x1800 : 0x1000) + 64*(x/side) + 2*(y/side);
        int attr = ram[base+1];
        int code = ram[base] + (!tile && (attr & 64) ? 256 : 0);
        int u = x % side, v = y % side;
        if (attr & 16) u = side - 1 - u;
        if (attr & 32) v = side - 1 - v;
        int pair = tile ? tiles[128*code + 64*(u/8) + 4*v + (u%8)/2] : chars[32*code + 4*v + u/2];
        return ((attr & 15) << 4) + (u & 1 ? pair & 15 : pair >> 4);
    }

    static unsigned mix(unsigned back, unsigned obj, bool use, bool opaque, uint64_t& carries) {
        unsigned result = 0;
        for (int i=0; i<3; ++i) {
            int a = (!use || !opaque || (obj & 8)) ? (back >> (4*i)) & 15 : 0;
            int b = use ? (obj >> (4*i+4)) & 15 : 0;
            int total = a + ((obj >> i) & 1 ? -b : b);
            if (total < 0) total = 0;
            if (total > 15) {
                ++carries;
                total = 31 - total;
            }
            result |= total << (4*i);
        }
        return result;
    }

    void layers(const Vboot& b, const Memory& ram, uint64_t tick) {
        if (tick < settle_until) {
            ++settling;
            return;
        }
        int x = b.h >= 267 ? b.h - 267 : b.h + 117;
        int y = b.v - 256 - (b.h < 267);
        if (flip) {
            x = 255 - x;
            y = 255 - y;
        }
        int tx = layer(ram, false, x, y);
        int sx = (x + scroll[0] + scroll[1]*256) & 511;
        int sy = (y + scroll[2] + scroll[3]*256) & 511;
        int bg = layer(ram, true, sx, sy);
        if (tx != b.text_px || bg != b.tile_px || (scroll[4] & 1) != b.tile_valid) {
            std::cerr << "tick=" << tick << " H" << b.h << " V" << b.v << " flip=" << flip << " x/y=" << x << "/" << y
                      << " tile " << sx << "/" << sy << "=" << unsigned(b.tile_px) << " expected=" << bg
                      << " text=" << unsigned(b.text_px) << " expected=" << tx << std::endl;
            throw std::runtime_error("Tilemap mismatch");
        }
        ++checked;
    }

public:
    VideoCheck() {
        load("text.bin", chars);
        load("tiles.bin", tiles);
    }

    void before(Vboot& b, const Memory& ram, uint64_t tick, const ObjectCheck& objects_ref) {
        sample = !b.rst && b.pxl_cen;
        if (b.rst) return;
        if (b.write && b.video_cs) {
            if (b.addr >> 8 == 0xc4) refresh = true;
            if ((b.addr & 0xff18) == 0xc308 && (b.addr & 7) < 5) scroll[b.addr & 7] = b.dout;
            if (b.addr >= 0xd000 || b.addr < 0xc400) settle_until = tick + 64;
        }
        bool read = b.read && b.video_cs && ((b.addr >> 8) == 0xc4 || b.addr >= 0xc800);
        if (read && reading) {
            auto mask = (b.addr & 0xfc00) == 0xcc00 ? 0xf0 : 0xff;
            require(((b.din ^ ram[b.addr & 8191]) & mask) == 0, "Video RAM readback");
        }
        if (read && !reading) ++reads;
        reading = read;
        if (b.map_flip != flip) {
            flip = b.map_flip;
            settle_until = tick + 64;
        }
        if (!sample) {
            unsigned pal = b.priority_addr;
            back_word = (ram[0x800+pal] << 4) | (ram[0xc00+pal] >> 4);
            return;
        }
        b.text_data = chars[b.text_addr];
        b.bg1_data = tiles[b.bg1_addr];
        const int row = b.v - (b.h < 267);
        if ((b.h >= 267 || b.h <= 138) && row >= 272 && row < 496) layers(b, ram, tick);
        const int line = b.v - (b.h < 268);
        check = (b.h >= 268 || b.h <= 139) && line >= 272 && line < 496;
        if (check) {
            bool top = (prior_text & 15) != 15;
            bool mid = !top && prior_enable && (prior_tile & 15) != 15;
            unsigned pal = top ? 768+prior_text : mid ? 256+prior_tile : b.pal_addr;
            require(pal == b.priority_addr, "Layer bank mismatch");
            enabled = top || prior_enable;
            unsigned back = back_word;
            unsigned obj = obj_word;
            bool allow = !(mid && (prior_vl & 128));
            bool opaque = (prior_vl & 15) != 15;
            uint64_t carries = 0;
            expected = mix(back, obj, !top && allow, opaque, carries);
            if (enabled) {
                if (position >= 0) {
                    require(palettes.back()[prior_vl & 127] == obj, "Object palette history");
                    samples.push_back({unsigned(position), unsigned(palettes.size()-1), back, pal >> 8, prior_vl, expected});
                }
                overflows += carries;
                if (top) ++text;
                else if (mid) ++bg1;
                else ++bg0;
                if (!top && allow && opaque) {
                    ++objects;
                    if (obj & 8) ++blends;
                }
                uint64_t unused = 0;
                bool direct = (b.text_px & 15) == 15 && !(pal & 256 && (prior_vl & 128));
                alternate += expected != mix(back, obj, direct, opaque, unused);
            } else {
                ++uncertain;
                last_undriven = tick / frame;
            }
        }
        if (b.v == 496 && b.h == 139) {
            if (tick < frame) first_output = output + enabled;
            replay(objects_ref, tick / frame);
        }
        position = objects_ref.scan_position();
        if (position >= 0 && refresh) {
            palettes.emplace_back();
            for (unsigned i=0; i<128; ++i) palettes.back()[i] = color(ram, i);
            refresh = b.write && (b.addr >> 8) == 0xc4;
        }
        prior_text = b.text_px;
        prior_tile = b.tile_px;
        prior_enable = b.tile_valid;
        prior_vl = b.vl;
        unsigned index = prior_vl & 127;
        obj_word = color(ram, index);
    }

    void after(const Vboot& b) {
        if (!sample) return;
        if (!check) {
            require(!b.valid && b.dac == 0, "Blanking");
            return;
        }
        require(b.valid == enabled, "Video validity");
        if (b.dac != expected) {
            std::cerr << "H" << b.h << " V" << b.v << " DAC=" << b.dac << " expected=" << expected << std::endl;
            throw std::runtime_error("Color mismatch");
        }
        if (capture && *capture) {
            unsigned pos = 3*((255-pixel%256)*224 + pixel/256);
            rgb[pos]   = 17*((b.dac >> 4) & 15);
            rgb[pos+1] = 17*(b.dac & 15);
            rgb[pos+2] = 17*((b.dac >> 8) & 15);
            if (++pixel == 224*256) {
                pixel = 0;
                if (++scan % capture_step == 0) {
                    std::ofstream out(std::string(capture)+"/"+std::to_string(scan)+".ppm", std::ios::binary);
                    out << "P6\n224 256\n255\n";
                    out.write(reinterpret_cast<const char*>(rgb.data()),rgb.size());
                    out.close();
                    require(out.good(), "Cannot write DAC frame");
                }
            }
        }
        if (enabled) {
            ++output;
            colors.set(b.dac);
            nonblank += b.dac != 0;
        }
    }

    void report(unsigned frames) const {
        std::cout << "video layers=" << checked << " settling=" << settling << " valid=" << output
                  << " undriven=" << uncertain << " last-undriven-frame=" << last_undriven << " nonblank=" << nonblank << " colors=" << colors.count()
                  << " BG0/BG1/TX=" << bg0 << "/" << bg1 << "/" << text << " objects=" << objects
                  << " blend=" << blends << " carries=" << overflows << " direct-text-diff=" << alternate
                  << " end-RAM-DAC-diff=" << end_diff << "/" << end_frames << " replayed=" << replayed
                  << " peak-diff=" << max_diff << " peak-frame=" << max_frame
                  << " readback=" << reads << std::endl;
        require(checked + settling == uint64_t(frames)*256*224 && checked > settling, "Tile coverage");
        require(replayed + first_output == output, "Replay coverage");
        require(output + uncertain == uint64_t(frames)*256*224 && output == bg0+bg1+text, "DAC coverage");
        if (frames >= 270) require(nonblank && colors.count() > 16 && bg0 && bg1 && text && objects && replayed, "Missing visible layer");
    }
};
