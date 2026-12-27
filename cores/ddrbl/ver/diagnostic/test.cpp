#include "Vjtddrbl_sound.h"
#include <array>
#include <algorithm>
#include <cstdio>
#include <fstream>
#include <stdexcept>
#include <string>

constexpr int hz = 24576000;
constexpr int ms = hz/1000;

template<size_t N> std::array<uint8_t,N> rom(const char *file) {
    std::array<uint8_t,N> data;
    std::ifstream f(file, std::ios::binary);
    if (!f.read(reinterpret_cast<char*>(data.data()), N) || f.peek()!=EOF)
        throw std::runtime_error(file);
    return data;
}

void check(bool ok, const char *what) {
    if (!ok) throw std::runtime_error(what);
}

int main(int argc, char **argv) {
    const bool tones=argc>1 && std::string(argv[1])=="ym";
    const std::string keys="ABCFG";
    unsigned tone=0;
    int count=0, edges=0, lastLevel=0, firstEdge=0, lastEdge=0, lo=0, hi=0;
    int selected = argc==1 ? -1 : tones ? 0 : std::stoi(argv[1]);
    check(selected>=-1 && selected<=9, "choose a slot 0 to 9");
    auto a6=rom<65536>("ddrbl-a6-64k.bin");
    auto e7=rom<131072>("e7.bin");
    Vjtddrbl_sound dut;
    dut.rom_ok=1;
    dut.shared_dout=0;
    int phase=0, command=0, last=-1, lastByte=-1, lastSample=-1;
    int start=-1, finish=-1, changes=0, bytes=0, heartbeat=0, slot=0;
    int attempts=0, pauses=0, request=0;
    bool session=false, tableRead=false, bodyRead=false;
    for (int tick=0; tick<8*hz; ++tick) {
        if (tick==ms*50) {
            session=true;
            if (selected>=0) command='S';
        }
        dut.rst=tick<256;
        dut.cen=tick%4==0;
        phase+=3579545;
        dut.ym_cen=dut.vlm_cen=phase>=hz;
        if (dut.ym_cen) phase-=hz;
        dut.HS=tick%1536<100;
        dut.VS=tick%(264*1536)<3072;
        dut.clk=0;
        int addr=dut.A;
        dut.rom_data=a6[0x8000 | dut.rom_addr];
        if (session) {
            if (addr==0xf804) dut.rom_data=1;
            if (addr==0xf808 || addr==0xf80c) dut.rom_data=command!=0;
            if (addr==0xfa00) dut.rom_data=command;
            if (last==0xfa00 && addr!=last) command=0;
        }
        dut.vlm_data=e7[dut.vlm_addr];
        dut.eval();
        if (tones && count==1 && tick-request>10*ms) {
            std::array<int,4> levels={dut.psga,dut.psgb,dut.psgc,int16_t(dut.fm_snd)};
            int lane=std::min(tone,3u);
            for (int j=0;j<4;j++) if (j!=lane) check(std::abs(levels[j])<4,"leakage");
            check(!dut.vlm_cs && !dut.psga_rcen && !dut.psgb_rcen && !dut.psgc_rcen,"tone isolation");
            int v=levels[lane];
            lo=std::min(lo,v);
            hi=std::max(hi,v);
            if (v>0 && lastLevel<=0) {
                if (!edges++) firstEdge=tick;
                lastEdge=tick;
            }
            lastLevel=v;
        } else if (tick>ms*10 && (!tones || pauses<3)) {
            check(!(dut.psga || dut.psgb || dut.psgc), "PSG output");
            check(std::abs(int16_t(dut.fm_snd))<4, "FM output");
        }
        if (dut.vlm_cs && dut.vlm_addr!=lastByte) {
            lastByte=dut.vlm_addr;
            ++bytes;
            tableRead |= lastByte==2*slot || lastByte==2*slot+1;
            int base=e7[2*slot]*256+e7[2*slot+1];
            bodyRead |= lastByte>=base && lastByte<base+16;
        }
        if (tick%512==0 && lastSample!=dut.vlm_snd) {
            ++changes;
            lastSample=dut.vlm_snd;
        }
        if (session && dut.rom_cs && addr!=last && addr>=0xfb00 && addr<0xfc00) {
            int marker=addr&0xff;
            int n=marker&15;
            switch (marker>>4) {
            case 4:
                check(marker==0x4a && selected>=0, "unexpected pause");
                if (tones && tone==keys.size()) {
                    if (++pauses==6) {
                        check(!dut.psga && !dut.psgb && !dut.psgc && std::abs(int16_t(dut.fm_snd))<4,"mute");
                        dut.final();
                        return 0;
                    }
                    break;
                }
                if (++pauses==1) changes=bytes=0;
                if (pauses==3) {
                    check(bytes==0 && changes<3, "speech during pause");
                    command=tones ? keys[tone] : '0'+selected;
                    slot=selected;
                    request=tick;
                }
                break;
            case 8:
                check(tones && tone<keys.size() && n==11+tone, "wrong YM selection");
                if (++count==1) {
                    request=tick;
                    lo=hi=edges=lastLevel=0;
                } else if (count==2) {
                    check(edges>10, "missing tone");
                    double freq=double(hz)*(edges-1)/(lastEdge-firstEdge);
                    printf("%c %.2f Hz, range %d to %d\n",keys[tone],freq,lo,hi);
                    fflush(stdout);
                    check(freq>450 && freq<550, "tone frequency");
                    int target=tone<3 ? 255 : tone==3 ? 16384 : 65536;
                    check(hi-lo>target*0.95 && hi-lo<=target, "tone amplitude");
                    count=0;
                    if (++tone==keys.size()) {
                        command='S';
                    } else command=keys[tone];
                }
                break;
            case 1:
                check(n==slot && command==0, "wrong command");
                if (selected>=0)
                    check(pauses==3 && tick-request<120*ms, "no resume");
                else
                    check(finish>0 && tick-finish>500*ms && tick-finish<550*ms, "gap");
                ++attempts;
                changes=bytes=heartbeat=0;
                tableRead=bodyRead=false;
                break;
            case 2:
                check(n==slot && attempts==1, "unexpected BSY");
                start=tick;
                break;
            case 7:
                check(n==slot, "wrong heartbeat");
                ++heartbeat;
                break;
            case 3:
                check(n==slot && heartbeat>0, "missing playback");
                if (start<0 && selected==-1) {
                    finish=tick;
                    break;
                }
                printf("slot %d busy %.2f ms, E7 transitions %d, audio changes %d, table %d body %d\n",
                       n,(tick-start)/double(ms),bytes,changes,tableRead,bodyRead);
                check(start>=0 && tick-start>100*ms, "short BSY");
                check(tableRead && bodyRead && bytes>20 && changes>100, "invalid voice");
                dut.final();
                return 0;
            default:
                throw std::runtime_error("timeout or unexpected marker");
            }
        }
        last=addr;
        dut.clk=1;
        dut.eval();
    }
    throw std::runtime_error("diagnostic stalled");
}
