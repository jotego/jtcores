# The standard PLL exposes the shifted 48 MHz clock as general[1].
# A reconfigurable game PLL is implemented as a Cyclone-V fPLL instead;
# its duplicated output is merged with counter[0].
# With JTFRAME_180SHIFT the pin is driven by an altddio_out cell from clk_rom,
# general[0], with its data inputs set to invert the clock. general[1] is then
# unused and optimised away, and the pin is general[0] shifted by 180 degrees.
set sdram_clk_src [get_pins {emu|pll|pll_inst|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk}]
if { [get_collection_size $sdram_clk_src] == 0 } {
    set sdram_clk_src [get_pins {emu|pll|pll_inst|altera_pll_i|general[1].gpll~PLL_OUTPUT_COUNTER|divclk}]
    if { [get_collection_size $sdram_clk_src] == 0 } {
        set sdram_clk_src [get_pins {emu|pll|pll_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}]
        create_generated_clock -name SDRAM_CLK -source $sdram_clk_src -divide_by 1 -phase 180 [get_ports SDRAM_CLK]
        # Read data reaches the pins about 1.5 clk_rom cycles after the SDRAM clock edge,
        # so clk_rom captures it on its second rising edge, as at 96 MHz
        set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to [get_clocks {emu|pll|pll_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}] -setup -end 2
        set_multicycle_path -from [get_clocks {SDRAM_CLK}] -to [get_clocks {emu|pll|pll_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}] -hold -end 1
    } else {
        create_generated_clock -name SDRAM_CLK -source $sdram_clk_src -divide_by 1 [get_ports SDRAM_CLK]
    }
} else {
    create_generated_clock -name SDRAM_CLK -source $sdram_clk_src -divide_by 1 -phase 180 [get_ports SDRAM_CLK]
}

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

# DB15 joystick splitter. JOY_CLK is bit 3 of the JCLOCKS counter, clk_sys/16
# (48 MHz clk_sys), and it clocks the splitter registers too
set jtframe_db15_clk [get_registers -nowarn {*|joy_db15:u_db15|JCLOCKS[3]}]
if { [get_collection_size $jtframe_db15_clk] > 0 } {
    create_generated_clock -name joy_db15_clk -divide_by 16 \
        -source [get_pins -compatibility_mode {*|joy_db15:u_db15|JCLOCKS[3]|clk}] \
        $jtframe_db15_clk
}
