-- Two picture lines (24 bit) in true dual-port block RAM (2K x 24 = 1.5 tiles).
-- Port A writes the new line and, in the free clocks, reads the other one at 15 kHz; its
-- output holds its value during writes. Port B reads at 31 kHz.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity line_store is
  port (
    clk_i  : in  std_logic;
    a_we_i : in  std_logic;
    a_a_i  : in  unsigned(10 downto 0);
    a_d_i  : in  std_logic_vector(23 downto 0);
    a_q_o  : out std_logic_vector(23 downto 0);
    b_a_i  : in  unsigned(10 downto 0);
    b_q_o  : out std_logic_vector(23 downto 0)
  );
end entity line_store;

architecture rtl of line_store is
  type t_ram is array (0 to 2047) of std_logic_vector(23 downto 0);
  signal ram : t_ram := (others => (others => '0'));
  attribute ram_style : string;
  attribute ram_style of ram : signal is "block";
begin

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      if a_we_i = '1' then
        ram(to_integer(a_a_i)) <= a_d_i;
      else
        a_q_o <= ram(to_integer(a_a_i));
      end if;
    end if;
  end process;

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      b_q_o <= ram(to_integer(b_a_i));
    end if;
  end process;

end architecture rtl;
