bind jtcps3_sound jtcps3_sound_properties u_properties(.*);

module jtcps3_sound_properties(
    input               rst, clk, cen, cen_alt, key_wr, sync_ready,
    input        [ 3:0] cpu_we, cpu_we_regs, cfg_we,
    input        [10:2] cpu_ram_addr, cfg_addr,
    input        [31:0] cpu_dout16, cfg_data, cfg_q,
    input        [ 3:0] voice,
    input        [ 4:0] st,
    input        [15:0] key_bitmap, key_rst, key_nx,
    input               voice_on, voice_rst, loop_en, voice_play,
    input        [23:0] start, end_addr, loop_addr, rom_addr,
    input        [15:0] step,
    input signed [15:0] vol_l, vol_r, snd_left, snd_right,
    input        [31:0] pos_nx, frac_nx,
    input signed [ 7:0] sample,
    input signed [27:0] acc_l, acc_r,
    input signed [23:0] mux_l, mux_r, pre_l, pre_r,
    input               rom_cs, rom_ok,
    input        [ 7:0] rom_data
);

localparam [4:0] REG1=0, REG2=1, REG3=2, REG4=3, REG5=4, REG7=5, POS=6, FRAC=7,
                 FETCH=9, SAMPLE=10, MIX=11, ACC=12, WPOS=20, WFRAC=21, NEXT=23;

reg [ 3:0] v;
reg        seen=0;
reg [31:0] m1, m2, m3, m4, m5, m7, mpos, mfrac, q_exp;
reg [10:2] q_addr;
reg        q_valid=0, pend=0, clean=0, quiet=0, wr_l=0;
reg        t_on=0, t_key=0, t_clean=0;
reg        e_valid=0, e_play=0;
reg [31:0] e_addr, e_pos, e_frac;
reg [15:0] keys;
reg signed [ 7:0] g_sample;
reg signed [31:0] sum_l, sum_r;

wire        mine    = voice==v;
wire        regs_wr = |cpu_we_regs && cpu_ram_addr[10:9]==0 && cpu_ram_addr[8:5]==v;
wire        regs_rd = cfg_addr[10:9]==0 && cfg_addr[8:5]==v;
wire        priv_rd = cfg_addr[10:7]==4'b1000 && cfg_addr[6:3]==v;
wire        clash   = regs_rd && regs_wr && cfg_addr==cpu_ram_addr;
wire        rising  = !key_bitmap[v] && key_nx[v];
wire        turn    = cen_alt && mine && st==REG1;
wire        mixed   = cen_alt && st==ACC && (voice!=0 || sync_ready);
wire [ 4:0] count   = st<=ACC ? (voice==0 ? 5'd16 : {1'b0,voice}) : {1'b0,voice}+5'd1;
wire signed [31:0] limit = {5'd0,count,22'd0};

wire [31:0] d_start = {m1[15:0],m1[31:16]} - 32'h40_0000;
wire [31:0] d_end   = {m5[15:0],m5[31:16]} - 32'h40_0000;
wire [31:0] d_loop  = {m4[15:0],m3[15: 0]} - 32'h40_0000;
wire [31:0] p_pos   = t_key ? 32'd0 : mpos;
wire [31:0] p_frac  = t_key ? 32'd0 : mfrac;
wire [31:0] n_pos   = p_pos + (p_frac>>12);
wire [31:0] n_addr  = d_start + n_pos;
wire        over    = n_addr >= d_end;
wire [31:0] w_pos   = over && m2[0] ? n_pos + d_loop - d_end : n_pos;
wire        ranged  = d_start[31:24]==0 && d_end[31:24]==0 && d_loop[31:24]==0 &&
                      n_pos[31:24]==0 && n_addr[31:24]==0;

function [31:0] stored(input [10:2] addr);
    stored = addr[10] ? (addr[2] ? mfrac : mpos) :
             addr[4:2]==1 ? m1 : addr[4:2]==2 ? m2 :
             addr[4:2]==3 ? m3 : addr[4:2]==4 ? m4 :
             addr[4:2]==5 ? m5 : m7;
endfunction

function bounded(input signed [23:0] product);
    bounded = product<=24'sh40_0000 && product>=-24'sh40_0000;
endfunction

function [31:0] merge(input [31:0] old, input [31:0] din, input [3:0] we);
    merge = { we[3] ? din[31:24] : old[31:24], we[2] ? din[23:16] : old[23:16],
              we[1] ? din[15: 8] : old[15: 8], we[0] ? din[ 7: 0] : old[ 7: 0] };
endfunction

function signed [15:0] limited(input signed [31:0] total);
    limited = total >= 32'sd16777216 ? 16'sd32767 :
              total < -32'sd16777216 ? -16'sd32768 : total[24:9];
endfunction

always @(posedge clk) begin
    v      <= v;
    seen   <= 1;
    wr_l   <= regs_wr;
    q_addr <= cfg_addr;
    q_valid<= (regs_rd && !clash) || priv_rd;
    q_exp  <= stored(cfg_addr);
    if( regs_wr ) case( cpu_ram_addr[4:2] )
        1: m1 <= merge(m1,cpu_dout16,cpu_we_regs);
        2: m2 <= merge(m2,cpu_dout16,cpu_we_regs);
        3: m3 <= merge(m3,cpu_dout16,cpu_we_regs);
        4: m4 <= merge(m4,cpu_dout16,cpu_we_regs);
        5: m5 <= merge(m5,cpu_dout16,cpu_we_regs);
        7: m7 <= merge(m7,cpu_dout16,cpu_we_regs);
        default:;
    endcase
    if( priv_rd && &cfg_we ) begin
        if( cfg_addr[2] ) mfrac <= cfg_data;
        else              mpos  <= cfg_data;
    end

    pend    <= rising || (pend && !turn);
    clean   <= (rising || clean) && !regs_wr;
    quiet   <= (turn ? !wr_l : quiet) && !regs_wr;
    t_clean <= (turn ? clean : t_clean) && !regs_wr;
    if( turn ) begin
        t_on  <= key_bitmap[v];
        t_key <= pend;
    end
    if( cen_alt && mine && st==FETCH ) begin
        e_valid <= quiet && ranged && t_on;
        e_play  <= !over || m2[0];
        e_addr  <= d_start + w_pos;
        e_pos   <= w_pos;
        e_frac  <= {20'd0,p_frac[11:0]} + (!over || m2[0] ? {16'd0,m3[31:16]} : 32'd0);
    end
    if( key_wr ) begin
        if( cpu_we[3] ) keys[15:8] <= cpu_dout16[31:24];
        if( cpu_we[2] ) keys[ 7:0] <= cpu_dout16[23:16];
    end
    if( cen_alt && st==SAMPLE ) g_sample <= voice_play ? rom_data : 8'd0;
    if( mixed ) begin
        sum_l <= (voice==0 ? 32'sd0 : sum_l) + mux_l;
        sum_r <= (voice==0 ? 32'sd0 : sum_r) + mux_r;
    end
    if( rst ) begin
        {pend,clean,quiet,t_on,t_key,t_clean,e_valid} <= 0;
        keys  <= 0;
        sum_l <= 0;
        sum_r <= 0;
    end

    if( !seen ) assume(rst);
    if( q_valid ) assume(cfg_q==q_exp);
`ifdef MIXER
    assume(bounded(pre_l) && bounded(pre_r));
`endif
`ifdef PRODUCT
    assert(pre_l==sample*vol_l && bounded(pre_l));
    assert(pre_r==sample*vol_r && bounded(pre_r));
`endif

    if( seen && !rst ) begin
        assert(st<=FRAC || (st>=FETCH && st<=ACC) || st==WPOS || st==WFRAC || st==NEXT);
        assert(cfg_we==(cen_alt && (st==WPOS || st==WFRAC) ? 4'hf : 4'h0));
`ifdef VOICE
        assert(key_nx==keys);
        assert(pend==key_rst[v]);
        if( cen_alt ) assert(q_addr==cfg_addr);
        if( cen_alt && mine && st<=FRAC && !wr_l ) assert(q_valid && q_exp==stored(cfg_addr));
        assert(!wr_l || (!quiet && !clean && !t_clean));
        if( t_clean && mine && st>REG1 ) assert(quiet);

        if( mine && st>REG1 ) begin
            assert(voice_on==t_on);
            assert(voice_rst==t_key);
            if( quiet ) begin
                assert(start==d_start[23:0]);
                if( st >REG2 ) assert(loop_en==m2[0]);
                if( st >REG3 ) assert(step==m3[31:16]);
                if( st==REG4 ) assert(loop_addr[15:0]==m3[15:0]);
                if( st >REG4 ) assert(loop_addr==d_loop[23:0]);
                if( st >REG5 ) assert(end_addr==d_end[23:0]);
                if( st >REG7 ) assert({vol_r,vol_l}==m7);
            end
            if( st==FRAC || st==FETCH ) assert(pos_nx ==p_pos);
            if( st==FETCH )             assert(frac_nx==p_frac);
            if( st >FETCH && !t_on )    assert(!voice_play);
            if( st >FETCH && e_valid ) begin
                assert(voice_play==e_play);
                assert(rom_addr==e_addr[23:0]);
                assert(pos_nx==e_pos && frac_nx==e_frac);
                if( st>WPOS  ) assert(mpos ==e_pos );
                if( st>WFRAC ) assert(mfrac==e_frac);
            end
        end
`endif
        assert(rom_cs==(st==SAMPLE && voice_play));
        if( !$past(rst) ) begin
            assert(cen_alt==!$past(cen_alt));
            if( $past(cen_alt && st==NEXT) ) assert(voice==$past(voice)+4'd1 && st==REG1);
            else assert($stable(voice));
            if( $past(rom_cs && !rom_ok) ) assert(rom_cs && $stable(rom_addr));
        end

`ifdef MIXER
        if( st==MIX || st==ACC ) assert(sample==g_sample);
        if( st==ACC ) assert(bounded(mux_l) && bounded(mux_r));
        assert(acc_l==sum_l && acc_r==sum_r);
        assert(sum_l<=limit && sum_l>=-limit);
        assert(sum_r<=limit && sum_r>=-limit);
        if( !$past(rst) ) begin
            if( $past(cen_alt && st==MIX) ) assert(mux_l==$past(pre_l) && mux_r==$past(pre_r));
            if( $past(mixed && voice==0) ) begin
                assert(snd_left ==limited($past(sum_l)));
                assert(snd_right==limited($past(sum_r)));
            end else begin
                assert($stable({snd_left,snd_right}));
            end
        end
`endif

        cover(rising && mine && st==POS  && cen_alt);
        cover(rising && mine && st==FRAC && cen_alt);
        cover(rising && turn);
        cover(t_key && t_clean && mine && st==SAMPLE && e_valid && !loop_en && rom_ok && rom_addr==24'h12345);
        cover(t_key && t_clean && mine && st==SAMPLE && e_valid && e_play && loop_en && e_pos!=0);
        cover(t_key && t_clean && mine && st==SAMPLE && e_valid && !e_play);
        cover(t_key && !quiet && mine && st==FETCH);
    end
end

endmodule
