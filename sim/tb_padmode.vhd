-- tb_padmode: map_pad for all buttons, pad modes and DISABLE UP (all 4096 combinations).
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity tb_padmode is
end entity;

architecture sim of tb_padmode is
begin
  process
    variable v : std_logic_vector(11 downto 0);
    variable p : t_player;
    variable up, f2, f3 : std_logic;
    variable errors : natural := 0;
  begin
    for i in 0 to 4095 loop
      v := std_logic_vector(to_unsigned(i, 12));          -- no_up, mode, ext, joy
      p := map_pad(v(4 downto 0), v(8 downto 5), v(10 downto 9), v(11));
      up := v(0); f2 := '0'; f3 := '0';
      if v(10 downto 9) = "01" or v(10 downto 9) = "11" then
        if v(11) = '1' and v(8) = '1' then up := '0'; end if;   -- only a pad loses its up
        if v(10) = '0' then up := up or v(5); f2 := v(6); else up := up or v(6); f2 := v(5); end if;
      elsif v(10 downto 9) = "10" then
        f3 := v(5); f2 := v(6);
      end if;
      if p.joy /= v(4 downto 1) & up or p.fire2 /= f2 or p.fire3 /= f3 then errors := errors + 1; end if;
    end loop;
    if errors = 0 then report "TB_PADMODE: PASS"; else report "TB_PADMODE: FAIL " & integer'image(errors) severity error; end if;
    wait;
  end process;
end architecture;
