-- VGA output of the ZX Spectrum Next Issue 5: 8-bit colour over 4 double data rate pins per
-- colour. In each pixel period a pin carries bit i, then bit i+4. A 74ALVC574 keeps bits 3:0
-- (rising edge of vgaclkn_o, middle of the period); the ADV7125 takes all bits at the next
-- rising edge of vgaclk_o. The colour pins run on clk_ph_i, a little later than the clocks, which
-- gives the DAC and the latch their hold time.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use work.atari_next_pkg.all;

library unisim;
use unisim.vcomponents.all;

entity vga_out_issue5 is
  port (
    clk_i     : in  std_logic;
    clk_ph_i  : in  std_logic;
    rst_i     : in  std_logic;
    rgb_i     : in  t_rgb24;
    hsync_n_i : in  std_logic;
    vsync_n_i : in  std_logic;
    rgb_r_o   : out std_logic_vector(3 downto 0);
    rgb_g_o   : out std_logic_vector(3 downto 0);
    rgb_b_o   : out std_logic_vector(3 downto 0);
    hsync_o   : out std_logic;
    vsync_o   : out std_logic;
    vgaclk_o  : out std_logic;
    vgaclkn_o : out std_logic
  );
end entity vga_out_issue5;

architecture rtl of vga_out_issue5 is
  signal rgb_half       : t_rgb24 := (others => '0');
  signal pins           : std_logic_vector(11 downto 0);
  -- sync delay behind the colour: two registers here; the ODDR cell stands against the colour ODDR
  signal hs_dly, vs_dly : std_logic_vector(1 downto 0) := "11";
begin

  -- clk_i -> falling edge of clk_ph_i: 0.59 period; from there to the ODDR: 0.5 period.
  process (clk_ph_i)
  begin
    if falling_edge(clk_ph_i) then
      rgb_half <= rgb_i;
    end if;
  end process;

  colour : for c in 0 to 2 generate
    pin : for i in 0 to 3 generate
      cell_i : ODDR
        generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '0', SRTYPE => "ASYNC")
        port map (Q => pins(4 * c + i), C => clk_ph_i, CE => '1',
                  D1 => rgb_half(8 * c + i), D2 => rgb_half(8 * c + i + 4),
                  R => rst_i, S => '0');
    end generate;
  end generate;

  rgb_b_o <= pins(3 downto 0);
  rgb_g_o <= pins(7 downto 4);
  rgb_r_o <= pins(11 downto 8);

  -- The ADV7125 pipeline makes the analogue colour two clocks late.
  process (clk_i)
  begin
    if rising_edge(clk_i) then
      hs_dly <= hs_dly(0) & hsync_n_i;
      vs_dly <= vs_dly(0) & vsync_n_i;
      if rst_i = '1' then
        hs_dly <= "11";
        vs_dly <= "11";
      end if;
    end if;
  end process;

  hs_cell : ODDR
    generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "ASYNC")
    port map (Q => hsync_o, C => clk_i, CE => '1', D1 => hs_dly(1), D2 => hs_dly(1), R => '0', S => rst_i);

  vs_cell : ODDR
    generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "ASYNC")
    port map (Q => vsync_o, C => clk_i, CE => '1', D1 => vs_dly(1), D2 => vs_dly(1), R => '0', S => rst_i);

  clk_cell : ODDR
    generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "ASYNC")
    port map (Q => vgaclk_o, C => clk_i, CE => '1', D1 => '1', D2 => '0', R => '0', S => rst_i);

  clkn_cell : ODDR
    generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "ASYNC")
    port map (Q => vgaclkn_o, C => clk_i, CE => '1', D1 => '0', D2 => '1', R => '0', S => rst_i);

end architecture rtl;
