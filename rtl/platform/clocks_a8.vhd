-- Clock generation: all clocks of the core from the 50 MHz oscillator with one MMCM.
-- VCO = 50 MHz / 2 * 45.375 = 1134.375 MHz.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;

library unisim;
use unisim.vcomponents.all;

entity clocks_a8 is
  port (
    clk50_i    : in  std_logic;
    clk_sys_o  : out std_logic;         --  28.359375 MHz
    clk_mem_o  : out std_logic;         -- 113.4375 MHz
    clk_cap_o  : out std_logic;         -- 113.4375 MHz, +112.5 degrees (2.755 ns)
    clk_ser_o  : out std_logic;         -- 141.796875 MHz
    clk_icap_o : out std_logic;         --  14.1796875 MHz
    clk_ph_o   : out std_logic;         --  28.359375 MHz, +33.75 degrees (3.306 ns)
    locked_o   : out std_logic
  );
end entity clocks_a8;

architecture rtl of clocks_a8 is
  signal ref_clk          : std_logic;
  signal fb_raw, fb_clk   : std_logic;
  signal raw_sys, raw_mem, raw_cap, raw_ser, raw_icap, raw_ph : std_logic;
begin

  ref_buf : BUFG port map (I => clk50_i, O => ref_clk);
  fb_buf  : BUFG port map (I => fb_raw,  O => fb_clk);

  mmcm_i : MMCME2_BASE
    generic map (
      BANDWIDTH        => "OPTIMIZED",
      CLKIN1_PERIOD    => 20.0,
      DIVCLK_DIVIDE    => 2,
      CLKFBOUT_MULT_F  => 45.375,
      CLKFBOUT_PHASE   => 0.0,
      CLKOUT0_DIVIDE_F => 40.0,
      CLKOUT0_PHASE    => 0.0,
      CLKOUT1_DIVIDE   => 10,
      CLKOUT1_PHASE    => 0.0,
      CLKOUT2_DIVIDE   => 10,
      CLKOUT2_PHASE    => 112.5,
      CLKOUT3_DIVIDE   => 8,
      CLKOUT3_PHASE    => 0.0,
      CLKOUT4_DIVIDE   => 80,
      CLKOUT4_PHASE    => 0.0,
      CLKOUT5_DIVIDE   => 40,
      CLKOUT5_PHASE    => 33.75
    )
    port map (
      CLKIN1   => ref_clk,
      CLKFBIN  => fb_clk,
      CLKFBOUT => fb_raw,
      CLKOUT0  => raw_sys,
      CLKOUT1  => raw_mem,
      CLKOUT2  => raw_cap,
      CLKOUT3  => raw_ser,
      CLKOUT4  => raw_icap,
      CLKOUT5  => raw_ph,
      LOCKED   => locked_o,
      PWRDWN   => '0',
      RST      => '0'
    );

  sys_buf  : BUFG port map (I => raw_sys,  O => clk_sys_o);
  mem_buf  : BUFG port map (I => raw_mem,  O => clk_mem_o);
  cap_buf  : BUFG port map (I => raw_cap,  O => clk_cap_o);
  ser_buf  : BUFG port map (I => raw_ser,  O => clk_ser_o);
  icap_buf : BUFG port map (I => raw_icap, O => clk_icap_o);
  ph_buf   : BUFG port map (I => raw_ph,   O => clk_ph_o);

end architecture rtl;
