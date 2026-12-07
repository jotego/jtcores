`timescale 1ns/1ps

// Behavioural Z8002 stub, for bench self-tests only (macro JTZ_STUB).
// It implements the interface contract of jtz8000_core (plan.md) for a
// handful of instructions, with the Zilog cycle counts and a 12-step bus
// transaction, so that the functional, timing and bus benches can be
// checked before the RTL exists. It is not a CPU model.
//
// Implemented: LD R,IM/R/IR/DA/X  LD IR/DA/X,R  LDB R,IM
//              ADD R,R/IM/IR/DA/X (C Z S V flags)  JR cc  JP cc,DA
// Anything else halts (sim_halted).
//
// Macro STUB_BUG=n injects a defect for the negative controls:
//   1: LD R,R takes one T-state more        2: ADD R,R leaves C clear
//   3: write DS three steps late            4: WAIT ignored
//   5: LD @R,R writes to address+2          6: ADD R,R makes a dummy read
//   7: bcap one step late                   8: WAIT sampled at step 6

module jtz8000_stub(
    input             rst,
    input             clk,
    input             cen,
    input             bwait,    // WAIT, active high
    input             nvi,
    input      [15:0] din,
    input      [ 7:0] ucode_data,
    output reg [15:0] addr,
    output reg [15:0] dout,
    output reg        rd,
    output reg        wr,
    output reg        bw,
    output reg        as,
    output reg        ds,
    output reg [ 3:0] st,
    output reg        ns,
    output reg        bcap,     // data capture step
    output     [ 7:0] ucode_addr,
    // simulation only
    output            sim_ni,
    output reg [15:0] sim_pc,
    output reg [15:0] sim_ir,
    output reg        sim_halted,
    output            sim_int
);

`ifndef STUB_BUG
    `define STUB_BUG 0
`endif

assign ucode_addr = 0;
assign sim_int    = 0;   // the stub has no interrupts

// register file with the hierarchical names of the contract
jtz8000_stub_regs u_regs();

reg ni_toggle=0, ni_last=0;
always @(posedge clk) ni_last <= ni_toggle;
assign sim_ni = ni_toggle != ni_last;

reg [15:0] ir, pc, w2, q;

task tick;
    begin
        @(posedge clk);
        while( !cen ) @(posedge clk);
    end
endtask

task idle_outputs;
    begin
        rd <= 0; wr <= 0; as <= 0; ds <= 0; st <= 4'b0000; bcap <= 0;
    end
endtask

task tstate;
    begin
        idle_outputs;
        repeat(4) tick;
    end
endtask

// one 12-step bus transaction. Wait is sampled at step 6 (T2 falling edge)
task bus(input [3:0] status, input wrn, input byten, input [15:0] a, input [15:0] d, output [15:0] qo);
    integer s, dson;
    begin
        dson = wrn ? (`STUB_BUG==3 ? 9 : 6) : 4;
        for( s=0; s<12; s=s+1 ) begin
            addr <= a; st <= status; bw <= byten; ns <= 1;
            rd <= ~wrn; wr <= wrn;
            as <= s<2;
            ds <= s>=dson && s<10;
            bcap <= s==(`STUB_BUG==7 ? 10 : 9);
            dout <= byten ? {d[7:0], d[7:0]} : d;
            if( s==(`STUB_BUG==8 ? 7 : 6) && `STUB_BUG!=4 ) while( bwait ) repeat(4) tick;
            if( s==10 && !wrn ) qo = din;
            tick;
        end
        idle_outputs;
    end
endtask

task fetch_next(input [15:0] a);
    begin
        bus(4'b1101, 0, 0, a, 0, q);
        ir = q;
        pc = a;
    end
endtask

task fetch_word(output [15:0] w);
    begin
        bus(4'b1100, 0, 0, pc+16'd2, 0, w);
    end
endtask

function cond(input [3:0] cc, input [15:0] fcw);
    reg c, z, s, v;
    begin
        c = fcw[7]; z = fcw[6]; s = fcw[5]; v = fcw[4];
        case( cc )
            4'h0: cond = 0;           4'h8: cond = 1;
            4'h1: cond = s^v;         4'h9: cond = ~(s^v);
            4'h2: cond = z|(s^v);     4'hA: cond = ~(z|(s^v));
            4'h3: cond = c|z;         4'hB: cond = ~(c|z);
            4'h4: cond = v;           4'hC: cond = ~v;
            4'h5: cond = s;           4'hD: cond = ~s;
            4'h6: cond = z;           4'hE: cond = ~z;
            4'h7: cond = c;           4'hF: cond = ~c;
        endcase
    end
endfunction

task add_flags(input [15:0] a, input [15:0] b);
    reg [16:0] r;
    reg [15:0] f;
    begin
        r = {1'b0,a} + {1'b0,b};
        f = u_regs.fcw & ~16'h00F0;
        f[7] = `STUB_BUG==2 ? 1'b0 : r[16];
        f[6] = r[15:0]==0;
        f[5] = r[15];
        f[4] = (a[15]==b[15]) && (r[15]!=a[15]);
        u_regs.fcw = f;
        u_regs.r[ir[3:0]] = r[15:0];
    end
endtask

task execute;
    reg [3:0] s4, d4;
    reg [15:0] ea;
    begin
        s4 = ir[7:4]; d4 = ir[3:0];
        casez( ir )
            16'b00100001_0000_????: begin // LD R,IM 7
                fetch_word(w2); tstate;
                u_regs.r[d4] = w2;
                fetch_next(pc+16'd4);
            end
            16'b10100001_????_????: begin // LD R,R 3
                if( `STUB_BUG==1 ) tstate;
                u_regs.r[d4] = u_regs.r[s4];
                fetch_next(pc+16'd2);
            end
            16'b00100001_????_????: begin // LD R,IR 7
                bus(4'b1000, 0, 0, u_regs.r[s4], 0, q); tstate;
                u_regs.r[d4] = q;
                fetch_next(pc+16'd2);
            end
            16'b1100_????_????????: begin // LDB R,IM 5
                tstate;
                if( ir[11] ) u_regs.r[ir[10:8]][7:0] = ir[7:0];
                else u_regs.r[ir[10:8]][15:8] = ir[7:0];
                tstate;
                fetch_next(pc+16'd2);
            end
            16'b01100001_????_????: if( s4!=0 ) begin // LD R,X 10
                fetch_word(w2);
                bus(4'b1000, 0, 0, w2+u_regs.r[s4], 0, q); tstate;
                u_regs.r[d4] = q;
                fetch_next(pc+16'd4);
            end else begin // LD R,DA 9
                fetch_word(w2);
                bus(4'b1000, 0, 0, w2, 0, q);
                u_regs.r[d4] = q;
                fetch_next(pc+16'd4);
            end
            16'b00101111_????_????: begin // LD @R,R 8 (ir[7:4]=dst, ir[3:0]=src)
                ea = u_regs.r[s4] + (`STUB_BUG==5 ? 16'd2 : 16'd0);
                bus(4'b1000, 1, 0, ea, u_regs.r[d4], q); tstate; tstate;
                fetch_next(pc+16'd2);
            end
            16'b01101111_????_????: begin // LD DA,R 11 / LD X,R 12
                fetch_word(w2);
                if( s4!=0 ) begin
                    bus(4'b1000, 1, 0, w2+u_regs.r[s4], u_regs.r[d4], q); tstate;
                end else
                    bus(4'b1000, 1, 0, w2, u_regs.r[d4], q);
                tstate; tstate;
                fetch_next(pc+16'd4);
            end
            16'b00000001_????_????: if( s4!=0 ) begin // ADD R,IR 7
                bus(4'b1000, 0, 0, u_regs.r[s4], 0, q); tstate;
                add_flags(u_regs.r[d4], q);
                fetch_next(pc+16'd2);
            end else begin // ADD R,IM 7
                fetch_word(w2); tstate;
                add_flags(u_regs.r[d4], w2);
                fetch_next(pc+16'd4);
            end
            16'b01000001_????_????: begin // ADD R,DA 9 / ADD R,X 10
                fetch_word(w2);
                if( s4!=0 ) begin
                    bus(4'b1000, 0, 0, w2+u_regs.r[s4], 0, q); tstate;
                end else
                    bus(4'b1000, 0, 0, w2, 0, q);
                add_flags(u_regs.r[d4], q);
                fetch_next(pc+16'd4);
            end
            16'b10000001_????_????: begin // ADD R,R 4
                if( `STUB_BUG==6 ) bus(4'b1000, 0, 0, 16'h2000, 0, q); else tstate;
                add_flags(u_regs.r[d4], u_regs.r[s4]);
                fetch_next(pc+16'd2);
            end
            16'b1110_????_????????: begin // JR cc 6
                tstate; tstate; tstate;
                if( cond(ir[11:8], u_regs.fcw) )
                    fetch_next(pc+16'd2+{{7{ir[7]}},ir[7:0],1'b0});
                else
                    fetch_next(pc+16'd2);
            end
            16'b01011110_0000_????: begin // JP cc,DA 7
                fetch_word(w2); tstate;
                if( cond(ir[3:0], u_regs.fcw) ) fetch_next(w2); else fetch_next(pc+16'd4);
            end
            default: begin
                $display("jtz8000_stub: unimplemented opcode %04X at %04X", ir, pc);
                sim_halted <= 1;
                forever tick;
            end
        endcase
    end
endtask

initial begin
    idle_outputs; addr = 0; dout = 0; bw = 0; ns = 1; sim_halted = 0; sim_pc = 0; sim_ir = 0;
end

always @(posedge rst) begin
    disable main;
    idle_outputs;
    sim_halted <= 0;
end

always @(negedge rst) begin : main
    repeat(3) tstate;
    bus(4'b1000, 0, 0, 16'h0002, 0, q); u_regs.fcw = q;
    bus(4'b1000, 0, 0, 16'h0004, 0, q);
    fetch_next(q);
    forever begin
        ni_toggle <= ~ni_toggle;
        sim_pc <= pc;
        sim_ir <= ir;
        execute;
    end
end

endmodule

module jtz8000_stub_regs;
    reg [15:0] r[0:15];
    reg [15:0] pc=0, fcw=0, psap=0;
endmodule
