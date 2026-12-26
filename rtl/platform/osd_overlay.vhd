-- OSD text layer: 32 x 16 characters, 8 x 8 font doubled to 16 x 16, in the middle of a
-- 720 x 576 picture, with a frame of 8 pixels. The result is a layer code, 3 clocks after x_i, y_i.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity osd_overlay is
  port (
    clk_i    : in  std_logic;
    en_i     : in  std_logic;
    x_i      : in  unsigned(9 downto 0);
    y_i      : in  unsigned(9 downto 0);
    scr_a_o  : out std_logic_vector(8 downto 0);  -- row * 32 + column
    scr_d_i  : in  std_logic_vector(7 downto 0);  -- same clock cycle
    font_a_o : out std_logic_vector(8 downto 0);  -- code * 8 + row
    font_d_i : in  std_logic_vector(7 downto 0);  -- one clock later
    layer_o  : out std_logic_vector(1 downto 0)   -- 0 picture, 1 frame, 2 paper, 3 ink
  );
end entity osd_overlay;

architecture rtl of osd_overlay is
  constant C_LEFT : natural := (720 - 512) / 2;
  constant C_TOP  : natural := (576 - 256) / 2;
  constant C_EDGE : natural := 8;

  -- stage 1: position in the text area
  signal tx, ty         : unsigned(9 downto 0) := (others => '0');
  signal box1, text1    : std_logic;
  signal box2, text2    : std_logic := '0';
  signal col2           : unsigned(2 downto 0) := (others => '0');
  signal inv2           : std_logic := '0';
  signal en1, en2       : std_logic := '0';
begin

  -- Positions left of or above the area wrap to large numbers.
  text1 <= '1' when tx < 512 and ty < 256 else '0';
  box1  <= '1' when (tx < 512 + C_EDGE or tx >= 1024 - C_EDGE) and
                    (ty < 256 + C_EDGE or ty >= 1024 - C_EDGE) else '0';

  scr_a_o  <= std_logic_vector(ty(7 downto 4)) & std_logic_vector(tx(8 downto 4));
  font_a_o <= scr_d_i(5 downto 0) & std_logic_vector(ty(3 downto 1));

  process (clk_i)
    variable dot : std_logic;
  begin
    if rising_edge(clk_i) then
      tx  <= x_i - C_LEFT;
      ty  <= y_i - C_TOP;
      en1 <= en_i;

      box2  <= box1;
      text2 <= text1;
      col2  <= tx(3 downto 1);
      inv2  <= scr_d_i(7);
      en2   <= en1;

      dot := font_d_i(to_integer(not col2)) xor inv2;   -- bit 7 is the left pixel
      if en2 = '0' or box2 = '0' then
        layer_o <= "00";
      elsif text2 = '0' then
        layer_o <= "01";
      else
        layer_o <= '1' & dot;
      end if;
    end if;
  end process;

end architecture rtl;
