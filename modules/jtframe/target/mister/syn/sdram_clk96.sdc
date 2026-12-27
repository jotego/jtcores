# The PLL drives SDRAM_CLK from general[5] (clk96sh) unless JTFRAME_180SHIFT is set.
# With JTFRAME_180SHIFT an altddio_out cell drives it from clk96, general[4], inverted.
set sdram_clk_src [get_pins -nowarn {emu|pll|pll_inst|altera_pll_i|general[5].gpll~PLL_OUTPUT_COUNTER|divclk}]
if { [get_collection_size $sdram_clk_src] > 0 } {
    create_generated_clock -name SDRAM_CLK -source $sdram_clk_src -divide_by 1 [get_ports SDRAM_CLK]
} else {
    set sdram_clk_src [get_pins -nowarn {emu|pll|pll_inst|altera_pll_i|cyclonev_pll|counter[4].output_counter|divclk}]
    if { [get_collection_size $sdram_clk_src] == 0 } {
        set sdram_clk_src [get_pins {emu|pll|pll_inst|altera_pll_i|general[4].gpll~PLL_OUTPUT_COUNTER|divclk}]
    }
    create_generated_clock -name SDRAM_CLK -source $sdram_clk_src -divide_by 1 -phase 180 [get_ports SDRAM_CLK]
}

set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to [get_clocks {emu|pll|pll_inst|altera_pll_i|general[4].gpll~PLL_OUTPUT_COUNTER|divclk}] -setup -end 2

set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to [get_clocks {emu|pll|pll_inst|altera_pll_i|general[4].gpll~PLL_OUTPUT_COUNTER|divclk}] -hold -end 1

# SDRAM data sheet timing: tAC 6 ns and tOH 3 ns for reads,
# tDS 1.5 ns and tDH 0.8 ns for commands, addresses and write data
set_input_delay -clock SDRAM_CLK -max 6 [get_ports SDRAM_DQ[*]]
set_input_delay -clock SDRAM_CLK -min 3 [get_ports SDRAM_DQ[*]]
set_output_delay -clock SDRAM_CLK -max 1.5 \
    [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQMH SDRAM_DQML \
                SDRAM_DQ[*] SDRAM_nCAS SDRAM_nCS SDRAM_nRAS SDRAM_nWE}]
set_output_delay -clock SDRAM_CLK -min -0.8 \
    [get_ports {SDRAM_A[*] SDRAM_BA[*] SDRAM_DQMH SDRAM_DQML \
                SDRAM_DQ[*] SDRAM_nCAS SDRAM_nCS SDRAM_nRAS SDRAM_nWE}]

# DB15 joystick splitter. JOY_CLK is bit 4 of the JCLOCKS counter, clk_sys/32
# (96 MHz clk_sys), and it clocks the splitter registers too
set jtframe_db15_clk [get_registers -nowarn {*|joy_db15:u_db15|JCLOCKS[4]}]
if { [get_collection_size $jtframe_db15_clk] > 0 } {
    create_generated_clock -name joy_db15_clk -divide_by 32 \
        -source [get_pins -compatibility_mode {*|joy_db15:u_db15|JCLOCKS[4]|clk}] \
        $jtframe_db15_clk
}
