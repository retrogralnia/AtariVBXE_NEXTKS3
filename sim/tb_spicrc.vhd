-- ============================================================================
-- tb_spicrc: spi_master CRC16 of the received bits (fast clock, mode 0).
--   A card model sends 512 data bytes + their CRC16-CCITT (MSB first): crc_o must be 0.
--   The same block with one bit flipped: crc_o /= 0. Received bytes are checked too.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_spicrc is
end entity;

architecture sim of tb_spicrc is
  signal clk : std_logic := '0';
  signal start, busy, sclk, mosi, miso, clr : std_logic := '0';
  signal rx : std_logic_vector(7 downto 0);
  signal crc : std_logic_vector(15 downto 0);
  signal tx_byte : std_logic_vector(7 downto 0) := x"FF";   -- byte the card sends next
  signal done : boolean := false;

  function crcb(c : unsigned(15 downto 0); v : natural) return unsigned is
    variable r : unsigned(15 downto 0) := c;
    variable d : unsigned(7 downto 0) := to_unsigned(v, 8);
  begin
    for k in 7 downto 0 loop
      if (r(15) xor d(k)) = '1' then r := (r(14 downto 0) & '0') xor x"1021";
      else r := r(14 downto 0) & '0'; end if;
    end loop;
    return r;
  end function;
begin
  clk <= not clk after 17.6 ns when not done;

  dut : entity work.spi_master
    port map (clk_i => clk, rst_i => '0', fast_i => '1', start_i => start, tx_i => x"FF",
              rx_o => rx, busy_o => busy, sclk_o => sclk, mosi_o => mosi, miso_i => miso,
              crc_clr_i => clr, crc_o => crc);

  -- card: MSB on MISO at the start of the byte, next bit after each falling edge (mode 0)
  card : process
    variable sh : std_logic_vector(7 downto 0);
  begin
    wait until start = '1';
    sh := tx_byte;
    miso <= sh(7);
    for b in 0 to 7 loop
      wait until falling_edge(sclk);
      sh := sh(6 downto 0) & '1';
      miso <= sh(7);
    end loop;
  end process;

  ctl : process
    variable c : unsigned(15 downto 0);
    variable v, errs : natural := 0;
    procedure xfer(b : natural) is
    begin
      tx_byte <= std_logic_vector(to_unsigned(b, 8));
      wait until rising_edge(clk);
      start <= '1';
      wait until rising_edge(clk);
      start <= '0';
      wait until rising_edge(clk);
      wait until busy = '0' and rising_edge(clk);
      if to_integer(unsigned(rx)) /= b then errs := errs + 1; end if;
    end procedure;
    procedure block_test(flip : boolean; expect_zero : boolean) is
    begin
      wait until rising_edge(clk);
      clr <= '1';
      wait until rising_edge(clk);
      clr <= '0';
      c := (others => '0');
      for i in 0 to 511 loop
        v := (i * 37 + 11) mod 256;
        c := crcb(c, v);
        if flip and i = 200 then v := v / 2 * 2 + 1 - v mod 2; end if;   -- bit 0 flipped
        xfer(v);
      end loop;
      xfer(to_integer(c(15 downto 8)));
      xfer(to_integer(c(7 downto 0)));
      if expect_zero then
        assert unsigned(crc) = 0 report "CRC not 0 after a good block" severity error;
        if unsigned(crc) /= 0 then errs := errs + 1; end if;
      else
        assert unsigned(crc) /= 0 report "CRC 0 after a bad block" severity error;
        if unsigned(crc) = 0 then errs := errs + 1; end if;
      end if;
    end procedure;
  begin
    wait for 100 ns;
    block_test(false, true);
    block_test(true, false);
    block_test(false, true);             -- cleared again: good block -> 0
    report "tb_spicrc: " & integer'image(errs) & " errors";
    if errs = 0 then report "tb_spicrc: PASS"; else report "tb_spicrc: FAIL" severity failure; end if;
    done <= true;
    wait;
  end process;
end architecture;
