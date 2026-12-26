-- tb_audio_mute: full level passes unchanged, mute gives exact silence, fades are monotonic.
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_audio_mute is
end entity;

architecture sim of tb_audio_mute is
  constant C_STEP : positive := 8;
  signal clk : std_logic := '0';
  signal rst, mute : std_logic := '1';
  signal l, r : std_logic_vector(15 downto 0);
  signal done : boolean := false;
begin
  clk <= not clk after 5 ns when not done;
  dut : entity work.audio_mute generic map (G_STEP => C_STEP)
    port map (clk_i => clk, rst_i => rst, mute_i => mute, l_i => x"7FFF", r_i => x"8000", l_o => l, r_o => r);

  process
    variable errors : natural := 0;
    procedure check(ok : boolean; what : string) is
    begin
      if ok then report "ok   " & what; else report "FAIL " & what severity error; errors := errors + 1; end if;
    end procedure;
    procedure fade(m : std_logic; what : string) is
      variable pl, pr : integer;
      variable good : boolean := true;
    begin
      pl := to_integer(signed(l)); pr := to_integer(signed(r));
      mute <= m;
      for i in 1 to 257 * C_STEP + 4 loop
        wait until falling_edge(clk);
        if m = '1' then good := good and to_integer(signed(l)) <= pl and to_integer(signed(r)) >= pr;
        else            good := good and to_integer(signed(l)) >= pl and to_integer(signed(r)) <= pr; end if;
        good := good and abs (to_integer(signed(l)) - pl) <= 128 and abs (to_integer(signed(r)) - pr) <= 128;
        pl := to_integer(signed(l)); pr := to_integer(signed(r));
      end loop;
      check(good, what & ": monotonic, no jump");
    end procedure;
  begin
    for i in 1 to 5 loop wait until falling_edge(clk); end loop;
    rst <= '0';
    check(l = x"0000" and r = x"0000", "silent after reset");
    fade('0', "fade in");
    check(l = x"7FFF" and r = x"8000", "full level unchanged");
    fade('1', "fade out");
    check(l = x"0000" and r = x"0000", "menu open: exact silence");
    fade('0', "fade in again");
    check(l = x"7FFF" and r = x"8000", "menu closed: full level again");
    if errors = 0 then report "TB_AUDIO_MUTE: PASS"; else report "TB_AUDIO_MUTE: FAIL" severity error; end if;
    done <= true; wait;
  end process;
end architecture;
