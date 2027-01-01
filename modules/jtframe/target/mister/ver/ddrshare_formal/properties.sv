bind jtframe_mister_ddrshare f_ddrshare_properties #(
    .QUIET(QUIET), .GUARD(GUARD)
) u_properties(.*);

module f_ddrshare_properties #(parameter QUIET=3, GUARD=12)(
    input        rst, clk, lhbl, game_rst,
    input [ 7:0] game_burstcnt, game_be, cap_burstcnt, cap_be, ddr_burstcnt, ddr_be,
    input [28:0] game_addr, cap_addr, ddr_addr,
    input [63:0] game_din, cap_din, ddr_din,
    input        game_rd, game_we, game_busy, dout_ready,
    input        cap_lock, cap_we, cap_busy,
    input        ddr_lock, ddr_busy, ddr_rd, ddr_we,
    input        own, near,
    input [ 3:0] quiet,
    input [ 7:0] wr_left,
    input [ 8:0] rd_left,
    input [ 5:0] tcnt, active
);

localparam [7:0] CAPLEN = 8'd4;
localparam       STALLS = GUARD-4-3;

reg  [5:0] act_len, blk_len;
reg        g_lhbl=0;

reg        valid=0, lhbl_l=0, own_l=0, measured=0, rising=0, first=0;
reg  [7:0] gwr=0, cwr=0, dwr=0;
reg  [8:0] grd=0;
reg        down=0;
reg  [5:0] hcnt=0;
reg  [3:0] waiting=0, stalls=0;

wire game_wr = game_we && !game_busy,
     game_rq = game_rd && !game_busy,
     cap_wr  = cap_we  && !cap_busy,
     ddr_wr  = ddr_we  && !ddr_busy,
     ddr_rq  = ddr_rd  && !ddr_busy;
wire quiet_game = !game_rd && !game_we && gwr==0 && grd==0;
wire [5:0] spent = (!cap_lock ? 6'd4 : cwr==0 ? 6'd0 : 6'd4-cwr[5:0]) + {2'd0,stalls};
wire in_guard   = lhbl ? hcnt+GUARD+2>=act_len : hcnt<=GUARD+1;

always @(posedge clk) begin
    valid  <= 1;
    lhbl_l <= lhbl;
    own_l  <= own;
    if( !valid ) begin
        assume(rst && game_rst);
    end else begin
        assume(!rst);
    end

    assume(act_len>=28 && act_len<36);
    assume(blk_len>=2  && blk_len<20);
`ifdef CHECK_COVER
    assume(act_len==28 && blk_len==18);
`endif
    act_len <= act_len;
    blk_len <= blk_len;
    assume(lhbl==g_lhbl);
    hcnt <= hcnt+1'd1;
    if( hcnt==(g_lhbl ? act_len : blk_len)-6'd1 ) begin
        hcnt   <= 0;
        g_lhbl <= !g_lhbl;
    end
    if( valid && lhbl && !lhbl_l ) rising <= 1;
    if( valid && !lhbl && lhbl_l && rising ) first <= 1;
    if( valid && lhbl && !lhbl_l && first ) measured <= 1;

    assume(!(game_rd && game_we));
    assume(!(game_rd && gwr!=0));
    assume(!(game_rd || game_we) || game_burstcnt!=0 && game_burstcnt<=128);
    assume(!game_rst || !game_rd && !game_we);
    assume(!dout_ready || grd!=0);
    assume(!(game_rd && grd!=0));
    if( valid && $past(valid) && $past((game_rd || game_we) && game_busy) && !game_rst )
        assume(game_rd==$past(game_rd) && game_we==$past(game_we) &&
            game_addr==$past(game_addr) && game_burstcnt==$past(game_burstcnt));
    if( game_rst ) begin
        gwr <= 0;
        grd <= 0;
    end else begin
        if( game_wr ) gwr <= gwr==0 ? game_burstcnt-8'd1 : gwr-8'd1;
        grd <= grd + (game_rq ? {1'b0,game_burstcnt} : 9'd0) - {8'd0,dout_ready};
    end

    assume(cap_burstcnt==CAPLEN);
    assume(cap_we==cap_lock);
    if( rst ) assume(!cap_lock);
    if( rst ) cwr <= 0;
    else if( cap_wr ) cwr <= cwr==0 ? CAPLEN-8'd1 : cwr-8'd1;
    if( cwr!=0 ) assume(cap_lock);
    if( valid && $past(valid) && $past(cap_wr) && $past(cwr)==1 ) assume(!cap_lock);
    if( valid && $past(valid) && $past(cap_lock && cap_busy) ) assume(cap_lock);

    if( game_rst && !own ) dwr <= 0;
    else if( ddr_wr ) begin
        dwr <= dwr==0 ? ddr_burstcnt-8'd1 : dwr-8'd1;
        if( dwr==0 ) down <= own;
    end

    stalls <= !own ? 4'd0 : ddr_busy && stalls!=15 ? stalls+1'd1 : stalls;
    assume(stalls<STALLS || !ddr_busy || !own);

    waiting <= (cap_lock && !own && quiet_game && !game_rst && !in_guard && measured) ? (&waiting ? waiting : waiting+1'd1) : 4'd0;

    if( valid && !rst ) begin
        assert(gwr==wr_left && grd==rd_left);
        assert(quiet<=QUIET);
`ifdef CHECK_BUS
        assert(!(game_wr || game_rq) || !own);
        assert(!cap_wr || own);
        assert(ddr_wr == (game_wr || cap_wr));
        assert(ddr_rq == game_rq);
        assert(ddr_lock==(own && cap_lock));
        if( own ) begin
            assert(ddr_addr==cap_addr && ddr_din==cap_din && ddr_be==cap_be && ddr_burstcnt==cap_burstcnt);
            assert(!ddr_rd);
        end else begin
            assert(ddr_addr==game_addr && ddr_din==game_din && ddr_be==game_be && ddr_burstcnt==game_burstcnt);
        end
        assert(cwr==0 || own);
        assert(dwr==(own ? cwr : gwr));
        if( ddr_wr && dwr!=0 ) assert(down==own);
        if( ddr_rq ) assert(dwr==0);
        if( own ) assert(gwr==0 && grd==0);
        if( own_l && !$past(cap_lock) ) assert(!own);
`endif
`ifdef CHECK_LINE
        assert(hcnt<(g_lhbl ? act_len : blk_len));
        if( hcnt>=2 ) assert(tcnt==hcnt-6'd1);
        if( measured ) assert(active==act_len-6'd1);
        assert(lhbl_l==(hcnt==0 ? !lhbl : lhbl) || !measured);
        if( measured ) begin
            assert(first && rising);
            if( lhbl && hcnt>=2 ) assert(near==(hcnt+GUARD>act_len));
            if( !lhbl ) assert(near==(hcnt<GUARD+2));
            if( own && lhbl ) assert(hcnt+GUARD<=act_len+1+spent);
        end
        assert(cwr<4);
        assert(cwr==0 || own);
        assert(stalls<=STALLS);
        assert(!own || cap_lock || own_l);
        assert(waiting>QUIET || quiet>=waiting);
        assert(waiting<=QUIET || quiet==QUIET);
        if( own && !own_l && measured )
            assert(lhbl ? hcnt+GUARD<=act_len+1 : hcnt>=GUARD);
        if( measured && lhbl_l && !lhbl ) assert(!own);
        assert(waiting<=QUIET+2);
`endif

        cover(measured && $past(own) && !own && game_rq);
        cover(measured && own && $past(own,3) && game_rd);
        cover(measured && own && lhbl);
        cover(measured && own && !own_l && !lhbl);
    end
end

endmodule
