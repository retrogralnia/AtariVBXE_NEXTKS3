-- 10:1 serialiser for one TMDS pair: OSERDESE2 master and slave at double data rate, then the
-- TMDS_33 output buffer. Bit 0 leaves first. rst_i must be released synchronously to clk_i.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;

library unisim;
use unisim.vcomponents.all;

entity tmds_serializer is
  port (
    clk_i     : in  std_logic;
    clk_ser_i : in  std_logic;          -- 5 x clk_i
    rst_i     : in  std_logic;
    sym_i     : in  std_logic_vector(9 downto 0);
    p_o       : out std_logic;
    n_o       : out std_logic
  );
end entity tmds_serializer;

architecture rtl of tmds_serializer is
  signal serial, link1, link2 : std_logic;
begin

  master : OSERDESE2
    generic map (
      DATA_RATE_OQ => "DDR", DATA_RATE_TQ => "SDR", DATA_WIDTH => 10,
      SERDES_MODE => "MASTER", TRISTATE_WIDTH => 1)
    port map (
      OQ => serial, OFB => open, TQ => open, TFB => open, TBYTEOUT => open,
      SHIFTOUT1 => open, SHIFTOUT2 => open,
      CLK => clk_ser_i, CLKDIV => clk_i, RST => rst_i, OCE => '1', TCE => '0',
      D1 => sym_i(0), D2 => sym_i(1), D3 => sym_i(2), D4 => sym_i(3),
      D5 => sym_i(4), D6 => sym_i(5), D7 => sym_i(6), D8 => sym_i(7),
      SHIFTIN1 => link1, SHIFTIN2 => link2,
      T1 => '0', T2 => '0', T3 => '0', T4 => '0', TBYTEIN => '0');

  slave : OSERDESE2
    generic map (
      DATA_RATE_OQ => "DDR", DATA_RATE_TQ => "SDR", DATA_WIDTH => 10,
      SERDES_MODE => "SLAVE", TRISTATE_WIDTH => 1)
    port map (
      OQ => open, OFB => open, TQ => open, TFB => open, TBYTEOUT => open,
      SHIFTOUT1 => link1, SHIFTOUT2 => link2,
      CLK => clk_ser_i, CLKDIV => clk_i, RST => rst_i, OCE => '1', TCE => '0',
      D1 => '0', D2 => '0', D3 => sym_i(8), D4 => sym_i(9),
      D5 => '0', D6 => '0', D7 => '0', D8 => '0',
      SHIFTIN1 => '0', SHIFTIN2 => '0',
      T1 => '0', T2 => '0', T3 => '0', T4 => '0', TBYTEIN => '0');

  pad : OBUFDS
    generic map (IOSTANDARD => "TMDS_33")
    port map (I => serial, O => p_o, OB => n_o);

end architecture rtl;
