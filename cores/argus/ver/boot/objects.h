/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

class ObjectCheck {
    using Memory = std::array<uint8_t,8192>;
    using Image = std::array<uint8_t,65536>;
    std::array<uint8_t,131072> rom{};
    Image queued, screen, live, previous, held;
    uint64_t compared = 0, opaque = 0, changed = 0, later = 0, earlier = 0, fixed = 0;
    unsigned lists = 0, changes = 0, late_frames = 0, early_frames = 0;
    unsigned margin = frame, bytes_copied = 0;
    unsigned peak = 0, peak_list = 0, peak_row = 0;
    bool valid = false;
    int position = -1;

    void render(const Memory& ram, Image& dest, bool stop = false) const {
        dest.fill(255);
        for (int n = 0; n < 96; ++n) {
            const auto p = ram.data() + 0x120b + 16 * (stop ? 0 : n);
            int attr = p[2];
            if (!(attr & 2)) continue;
            int code = p[3] + ((attr & 192) << 2);
            for (int v = 0; v < 16; ++v) {
                int row = (p[0] + v) & 255;
                int y = attr & 32 ? 15-v : v;
                for (int u = 0; u < 16; ++u) {
                    int col = p[1] + u - (attr & 1 ? 256 : 0);
                    if (col < 0 || col > 255) continue;
                    int x = u - (n == 95 && v == 15 && u == 15);
                    if (attr & 16) x = 15 - x;
                    int pair = rom[code*128 + (x/8)*64 + 4*y + (x%8)/2];
                    int pen = x & 1 ? pair & 15 : pair >> 4;
                    if (pen != 15) dest[256*row+col] = (p[4] << 4) | pen;
                }
            }
        }
    }

    void count_rows(const Memory& ram) {
        std::array<unsigned,256> rows{};
        for (int n = 0; n < 96; ++n) {
            const auto p = ram.data() + 0x120b + 16 * n;
            if (!(p[2] & 2) || ((p[2] & 1) && p[1] <= 240)) continue;
            for (unsigned v = 0; v < 16; ++v) {
                unsigned row = (p[0] + v) & 255;
                if (row < 16 || row >= 240) continue;
                if (++rows[row] > peak) {
                    peak = rows[row];
                    peak_list = lists;
                    peak_row = row;
                }
            }
        }
    }

    static unsigned differences(const Image& a, const Image& b) {
        unsigned count = 0;
        for (int i = 16*256; i < 240*256; ++i) count += a[i] != b[i];
        return count;
    }

public:
    ObjectCheck() {
        std::ifstream input("objects.bin", std::ios::binary);
        input.read(reinterpret_cast<char*>(rom.data()), rom.size());
        require(input && input.peek() == EOF, "Bad object ROM size");
        screen.fill(255);
    }

    void before(Vboot& b, const Memory& ram, uint64_t tick) {
        position = -1;
        if (b.rst) return;
        if (b.start) bytes_copied = 0;
        if (b.list_we && !bytes_copied) {
            render(ram, queued);
            render(ram, held, true);
            ++lists;
            count_rows(ram);
        }
        if (b.list_we && ++bytes_copied == bytes) {
            unsigned phase = tick % frame;
            require(phase < 280 * line, "Object list missed V500");
            if (280 * line - phase < margin) margin = 280 * line - phase;
        }
        if (!b.pxl_cen) return;
        b.obj_data = rom[b.obj_addr];
        if (b.v == 500 && b.h == 128) {
            require(bytes_copied == bytes, "Incomplete list at draw start");
            previous = screen;
            screen = queued;
            valid = true;
        }
        if (!valid) return;
        if (b.v == 272 && b.h == 267) {
            render(ram, live);
            auto first = differences(screen, live);
            auto prior = differences(screen, previous);
            early_frames += first != 0;
            earlier += first;
            changes += prior != 0;
            changed += prior;
            fixed += differences(screen, held);
        }
        if (b.v == 496 && b.h == 139) {
            render(ram, live);
            auto last = differences(screen, live);
            late_frames += last != 0;
            later += last;
        }
        if (b.h < 267 && b.h > 138) return;
        int y = b.v - 256 - (b.h < 267);
        if (y < 16 || y >= 240) return;
        int x = b.h >= 267 ? b.h - 267 : b.h + 117;
        if (b.map_flip) {
            x = b.v == 496 && b.h == 138 ? 1 : 255 - x;
            y = 255 - y;
        }
        position = 256*y+x;
        auto expected = screen[position];
        if (b.vl != expected) {
            std::cerr << "List " << lists << " H" << b.h << " V" << b.v << " (" << x << "," << y
                      << ") VL=" << unsigned(b.vl) << " expected=" << unsigned(expected) << std::endl;
            throw std::runtime_error("Object SRAM mismatch");
        }
        ++compared;
        opaque += expected != 255;
    }

    int scan_position() const { return position; }
    uint8_t end_pixel(unsigned i) const { return live.at(i); }

    void report(unsigned frames) const {
        std::cout << "objects lists=" << lists << " pixels=" << compared << " opaque=" << opaque
                  << " min-spare-ticks=" << margin << " previous-diff=" << changed << "/" << changes
                  << " at-scan-start=" << earlier << "/" << early_frames << " at-scan-end=" << later << "/" << late_frames
                  << " stalled-diff=" << fixed << " max-objects-per-line=" << peak
                  << " list=" << peak_list << " row=" << peak_row << std::endl;
        require(lists == frames && compared == uint64_t(frames-1)*256*224, "Object coverage");
        if (frames >= 270) require(opaque && changed && fixed, "No moving objects");
    }
};
