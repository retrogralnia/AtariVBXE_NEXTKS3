-- Scanner for the keyboard membrane of the ZX Next (8 rows, 7 columns).
-- A scan has nine intervals: one per row and one with no row driven, which the Issue 5
-- membrane needs. Columns are sampled at the end of an interval, when the lines have settled.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use work.atari_next_pkg.all;

entity membrane_scan is
  port (
    clk_i   : in  std_logic;
    rst_i   : in  std_logic;
    col_i   : in  std_logic_vector(6 downto 0);   -- active low, 6:5 = extra keys
    row_n_o : out std_logic_vector(7 downto 0);   -- '0' = selected row
    keys_o  : out t_zx_keys
  );
end entity membrane_scan;

architecture rtl of membrane_scan is
  constant C_COLS   : positive := 7;
  constant C_ROWS   : positive := 8;
  constant C_SETTLE : positive := C_CLK_SYS_HZ / 10000 * 13 / 10;   -- 130 us

  signal col_meta, col_sync : std_logic_vector(C_COLS - 1 downto 0) := (others => '1');
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of col_meta : signal is "TRUE";
  attribute ASYNC_REG of col_sync : signal is "TRUE";

  signal wait_cnt : natural range 0 to C_SETTLE - 1 := 0;
  signal slot     : natural range 0 to C_ROWS := C_ROWS;      -- C_ROWS = no row driven
  signal keys     : t_zx_keys := (others => '0');
begin

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      col_meta <= col_i;
      col_sync <= col_meta;

      if rst_i = '1' then
        wait_cnt <= 0;
        slot     <= C_ROWS;
        keys     <= (others => '0');
        row_n_o  <= (others => '1');
      else
        -- registered decoder, so the rows have no glitches
        for r in 0 to C_ROWS - 1 loop
          if slot = r then
            row_n_o(r) <= '0';
          else
            row_n_o(r) <= '1';
          end if;
        end loop;

        if wait_cnt /= C_SETTLE - 1 then
          wait_cnt <= wait_cnt + 1;
        else
          wait_cnt <= 0;
          if slot = C_ROWS then
            slot <= 0;
          else
            slot <= slot + 1;
          end if;
          for r in 0 to C_ROWS - 1 loop
            if slot = r then
              keys(r * C_COLS + C_COLS - 1 downto r * C_COLS) <= not col_sync;
            end if;
          end loop;
        end if;
      end if;
    end if;
  end process;

  keys_o <= keys;

end architecture rtl;
