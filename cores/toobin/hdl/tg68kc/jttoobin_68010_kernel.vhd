-- SPDX-FileCopyrightText: 2026 Andrea Bogazzi
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Date: 02-12-2026

library ieee;
use ieee.std_logic_1164.all;

entity jttoobin_68010_kernel is
    port (
        clk         : in  std_logic;
        rstn        : in  std_logic;
        ce          : in  std_logic;
        din         : in  std_logic_vector(15 downto 0);
        ipln        : in  std_logic_vector( 2 downto 0);
        addr        : out std_logic_vector(31 downto 0);
        dout        : out std_logic_vector(15 downto 0);
        rnw         : out std_logic;
        udsn        : out std_logic;
        ldsn        : out std_logic;
        bus_state   : out std_logic_vector( 1 downto 0);
        fc          : out std_logic_vector( 2 downto 0);
        skip_fetch  : out std_logic
    );
end entity;

architecture rtl of jttoobin_68010_kernel is
begin
    u_cpu: entity work.TG68KdotC_Kernel
        generic map (
            SR_Read       => 1,
            VBR_Stackframe => 1,
            extAddr_Mode  => 0,
            MUL_Mode      => 0,
            DIV_Mode      => 0,
            BitField      => 0,
            BarrelShifter => 0
        )
        port map (
            clk            => clk,
            nReset         => rstn,
            clkena_in      => ce,
            data_in        => din,
            IPL            => ipln,
            IPL_autovector => '1',
            berr           => '0',
            CPU            => "01",
            addr_out       => addr,
            data_write     => dout,
            nWr            => rnw,
            nUDS           => udsn,
            nLDS           => ldsn,
            busstate       => bus_state,
            nResetOut      => open,
            FC             => fc,
            clr_berr       => open,
            skipFetch      => skip_fetch,
            regin_out      => open,
            CACR_out       => open,
            VBR_out        => open
        );
end architecture;
