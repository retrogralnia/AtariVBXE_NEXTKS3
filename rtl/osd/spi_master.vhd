-- SPI master for the SD cards: mode 0, MSB first, one byte per start pulse, with a CRC-16
-- (x^16 + x^12 + x^5 + 1) over the received bits.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;

entity spi_master is
  port (
    clk_i     : in  std_logic;
    rst_i     : in  std_logic;
    fast_i    : in  std_logic;                      -- 0: clk/80, 1: clk/8
    start_i   : in  std_logic;                      -- one clock; ignored while busy
    tx_i      : in  std_logic_vector(7 downto 0);
    rx_o      : out std_logic_vector(7 downto 0);
    busy_o    : out std_logic;
    sclk_o    : out std_logic;
    mosi_o    : out std_logic;
    miso_i    : in  std_logic;
    crc_clr_i : in  std_logic;
    crc_o     : out std_logic_vector(15 downto 0)
  );
end entity spi_master;

architecture rtl of spi_master is
  constant C_HALF_FAST : positive := 4;             -- clocks per half SCLK period
  constant C_HALF_SLOW : positive := 40;

  signal timer    : natural range 0 to C_HALF_SLOW - 1 := 0;
  signal bits     : natural range 0 to 8 := 0;      -- bits still to be clocked out
  signal fast     : std_logic := '0';
  signal sclk     : std_logic := '0';
  signal mosi     : std_logic := '1';
  signal miso_q   : std_logic := '1';
  signal take_bit : std_logic := '0';
  signal busy     : std_logic := '0';
  signal tx_sr    : std_logic_vector(6 downto 0) := (others => '1');
  signal rx_sr    : std_logic_vector(7 downto 0) := (others => '1');
  signal crc      : std_logic_vector(15 downto 0) := (others => '0');

  function half_period(f : std_logic) return natural is
  begin
    if f = '1' then
      return C_HALF_FAST - 1;
    end if;
    return C_HALF_SLOW - 1;
  end function;
begin

  process (clk_i)
    variable fb : std_logic;
  begin
    if rising_edge(clk_i) then
      -- This register loads MISO at the same edge that ends the SCLK high phase. The card
      -- answers to that edge later, so the value is the bit that belongs to the high phase,
      -- taken at the last possible moment. take_bit marks the clock after it.
      miso_q   <= miso_i;
      take_bit <= '0';

      if busy = '0' then
        if start_i = '1' then
          busy  <= '1';
          fast  <= fast_i;
          timer <= half_period(fast_i);
          bits  <= 8;
          mosi  <= tx_i(7);
          tx_sr <= tx_i(6 downto 0);
        end if;
      elsif bits = 0 then
        busy <= '0';                    -- the last bit is being stored now
      elsif timer /= 0 then
        timer <= timer - 1;
      else
        timer <= half_period(fast);
        sclk  <= not sclk;
        if sclk = '1' then
          take_bit <= '1';
          bits     <= bits - 1;
          mosi     <= tx_sr(6);         -- ends with '1', the idle level
          tx_sr    <= tx_sr(5 downto 0) & '1';
        end if;
      end if;

      if take_bit = '1' then
        rx_sr <= rx_sr(6 downto 0) & miso_q;
        fb    := crc(15) xor miso_q;
        crc   <= crc(14 downto 0) & '0';
        crc(0)  <= fb;
        crc(5)  <= crc(4) xor fb;
        crc(12) <= crc(11) xor fb;
      end if;
      if crc_clr_i = '1' then
        crc <= (others => '0');
      end if;

      if rst_i = '1' then
        busy     <= '0';
        take_bit <= '0';
        bits     <= 0;
        sclk     <= '0';
        mosi     <= '1';
        tx_sr    <= (others => '1');
        rx_sr    <= (others => '1');
        crc      <= (others => '0');
      end if;
    end if;
  end process;

  rx_o   <= rx_sr;
  busy_o <= busy;
  sclk_o <= sclk;
  mosi_o <= mosi;
  crc_o  <= crc;

end architecture rtl;
