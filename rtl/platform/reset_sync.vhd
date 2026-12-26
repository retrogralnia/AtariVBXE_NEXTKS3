-- Reset synchroniser: asserts at once, releases on a clock edge about 16 clocks after the input.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;

entity reset_sync is
  port (
    clk_i    : in  std_logic;
    arst_n_i : in  std_logic;           -- asynchronous, active low
    rst_o    : out std_logic            -- active high
  );
end entity reset_sync;

architecture rtl of reset_sync is
  -- '1' = still in reset; zeros move in from the low end
  signal pipe : std_logic_vector(15 downto 0) := (others => '1');

  attribute ASYNC_REG : string;
  attribute ASYNC_REG of pipe : signal is "TRUE";
  attribute SHREG_EXTRACT : string;
  attribute SHREG_EXTRACT of pipe : signal is "NO";
begin

  process (clk_i, arst_n_i)
  begin
    if arst_n_i = '0' then
      pipe <= (others => '1');
    elsif rising_edge(clk_i) then
      pipe <= pipe(pipe'high - 1 downto 0) & '0';
    end if;
  end process;

  rst_o <= pipe(pipe'high);

end architecture rtl;
