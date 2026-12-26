-- One-bit audio DAC: first-order sigma-delta modulator, one output bit per clock.
-- The board filters the output with an RC low-pass; silence gives 50 % duty.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sigma_delta_dac is
  port (
    clk_i : in  std_logic;
    rst_i : in  std_logic;
    pcm_i : in  std_logic_vector(15 downto 0);  -- signed
    dac_o : out std_logic
  );
end entity sigma_delta_dac;

architecture rtl of sigma_delta_dac is
  -- low 16 bits: remaining error; bit 16: carry = output bit
  signal err : unsigned(16 downto 0) := (others => '0');
begin

  process (clk_i)
    variable level : unsigned(15 downto 0);
  begin
    if rising_edge(clk_i) then
      level := unsigned(pcm_i);
      level(15) := not level(15);       -- signed to offset binary
      err <= ('0' & err(15 downto 0)) + level;
      if rst_i = '1' then
        err <= (others => '0');
      end if;
    end if;
  end process;

  dac_o <= err(16);

end architecture rtl;
