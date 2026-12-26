-- One TMDS channel (HDMI 1.3a, 5.4): video coding with DC balance, control codes, TERC4 and
-- the guard band code that is not a TERC4 code. Latency: 2 clocks.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package tmds_pkg is
  subtype t_symbol is std_logic_vector(9 downto 0);         -- bit 0 is sent first
  type t_tmds_mode is (TM_CONTROL, TM_VIDEO, TM_TERC4, TM_GUARD);
end package tmds_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.tmds_pkg.all;

entity tmds_channel is
  port (
    clk_i  : in  std_logic;
    mode_i : in  t_tmds_mode;
    data_i : in  std_logic_vector(7 downto 0);   -- TM_VIDEO: 7:0, TM_TERC4: 3:0, TM_CONTROL: 1:0
    sym_o  : out t_symbol
  );
end entity tmds_channel;

architecture rtl of tmds_channel is

  type t_code_table is array (natural range <>) of t_symbol;
  -- 0-15 TERC4, 16-19 control codes, 20-31 guard band
  constant C_FIXED : t_code_table(0 to 31) := (
    "1010011100", "1001100011", "1011100100", "1011100010",
    "0101110001", "0100011110", "0110001110", "0100111100",
    "1011001100", "0100111001", "0110011100", "1011000110",
    "1010001110", "1001110001", "0101100011", "1011000011",
    "1101010100", "0010101011", "0101010100", "1010101011",
    others => "0100110011");

  function count_ones (v : std_logic_vector) return natural is
    variable n : natural range 0 to 8 := 0;
  begin
    for i in v'range loop
      if v(i) = '1' then n := n + 1; end if;
    end loop;
    return n;
  end function;

  signal video1  : std_logic := '0';
  signal fixed1  : t_symbol := (others => '0');
  signal word1   : std_logic_vector(8 downto 0) := (others => '0');  -- transition-minimised
  signal excess1 : signed(3 downto 0) := (others => '0');            -- (ones - zeros) / 2, -4 .. 4
  signal balance : signed(4 downto 0) := (others => '0');            -- running (ones - zeros) / 2
  signal sym     : t_symbol := (others => '0');

begin

  process (clk_i)
    variable ones     : natural range 0 to 8;
    variable use_xnor : std_logic;
    variable w        : std_logic_vector(7 downto 0);
    variable index    : unsigned(4 downto 0);
    variable flip     : std_logic;
  begin
    if rising_edge(clk_i) then
      -- stage 1: code with few transitions, or table entry
      ones := count_ones(data_i);
      use_xnor := '0';
      if ones > 4 or (ones = 4 and data_i(0) = '0') then use_xnor := '1'; end if;
      w(0) := data_i(0);
      for i in 1 to 7 loop
        w(i) := w(i - 1) xor data_i(i) xor use_xnor;
      end loop;
      word1   <= not use_xnor & w;
      excess1 <= to_signed(count_ones(w) - 4, 4);

      case mode_i is
        when TM_TERC4   => index := '0' & unsigned(data_i(3 downto 0));
        when TM_CONTROL => index := "100" & unsigned(data_i(1 downto 0));
        when others     => index := "11111";
      end case;
      fixed1 <= C_FIXED(to_integer(index));
      if mode_i = TM_VIDEO then video1 <= '1'; else video1 <= '0'; end if;

      -- stage 2: DC balance
      if video1 = '0' then
        sym     <= fixed1;
        balance <= (others => '0');
      else
        if balance = 0 or excess1 = 0 then
          flip := not word1(8);
        else
          flip := not (balance(4) xor excess1(3));       -- same sign: send the inverse
        end if;
        sym(9) <= flip;
        sym(8) <= word1(8);
        if flip = '1' then
          sym(7 downto 0) <= not word1(7 downto 0);
        else
          sym(7 downto 0) <= word1(7 downto 0);
        end if;
        -- bits 9:8 = "11" add one, "00" subtract one, "10"/"01" nothing
        if flip = '1' then
          balance <= balance - excess1 + signed'("0000" & word1(8));
        else
          balance <= balance + excess1 - signed'("0000" & not word1(8));
        end if;
      end if;
    end if;
  end process;

  sym_o <= sym;

end architecture rtl;
