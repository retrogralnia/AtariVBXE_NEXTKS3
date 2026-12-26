-- Restarts the FPGA with the ZX Next core: writes WBSTAR and the IPROG command to ICAPE2
-- (UG470, "IPROG Reconfiguration").
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;

library unisim;
use unisim.vcomponents.all;

entity multiboot_reload is
  port (
    clk_i     : in std_logic;           -- clk_icap, below 20 MHz
    trigger_i : in std_logic            -- level from a clk_sys register
  );
end entity multiboot_reload;

architecture rtl of multiboot_reload is

  -- Warm boot address. With the flash in 32-bit address mode WBSTAR holds the
  -- byte address / 256; the ZX Next core is stored at 0x220000.
  constant C_WBSTAR : std_logic_vector(31 downto 0) := x"00002200";

  type t_script is array (natural range <>) of std_logic_vector(31 downto 0);
  constant C_SCRIPT : t_script(0 to 7) := (
    x"FFFFFFFF",                        -- dummy word
    x"AA995566",                        -- sync word
    x"20000000",                        -- NOOP
    x"30020001",                        -- write one word to WBSTAR
    C_WBSTAR,
    x"30008001",                        -- write one word to CMD
    x"0000000F",                        -- IPROG
    x"20000000");                       -- NOOP

  -- ICAPE2 takes every byte with bit 0 in the place of bit 7 (UG470, "SelectMAP data ordering").
  function icap_order(w : std_logic_vector(31 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(31 downto 0);
  begin
    for byte in 0 to 3 loop
      for b in 0 to 7 loop
        r(byte * 8 + b) := w(byte * 8 + 7 - b);
      end loop;
    end loop;
    return r;
  end function;

  -- Synchroniser; bit 0 is the first flip-flop (named in the timing constraints).
  signal trg_s : std_logic_vector(1 downto 0) := "00";
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of trg_s : signal is "TRUE";

  signal step   : natural range 0 to C_SCRIPT'length := 0;
  signal icap_i : std_logic_vector(31 downto 0) := (others => '1');
  signal cs_n   : std_logic := '1';

begin

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      trg_s <= trg_s(0) & trigger_i;

      cs_n <= '1';
      if step = C_SCRIPT'length then
        null;                           -- script sent; the FPGA is about to restart
      elsif step /= 0 or trg_s(1) = '1' then
        cs_n   <= '0';
        icap_i <= icap_order(C_SCRIPT(step));
        step   <= step + 1;
      end if;
    end if;
  end process;

  icap : ICAPE2
    generic map (ICAP_WIDTH => "X32")
    port map (
      CLK   => clk_i,
      CSIB  => cs_n,
      RDWRB => '0',                     -- write only
      I     => icap_i,
      O     => open
    );

end architecture rtl;
