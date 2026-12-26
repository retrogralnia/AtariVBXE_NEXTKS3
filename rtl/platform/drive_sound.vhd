-- Synthesised sound of the head of a 5.25" disk drive, mixed into the stereo sound.
-- A head step is a kick into a damped resonator plus a short noise burst; a row of steps
-- becomes the typical buzz. A track change buzzes for at least G_MIN steps. When the
-- head returns to track 0 it then hits the stop: G_KNOCKS slower, sharp and short knocks.
-- One sample is computed every G_TICK clocks (48 kHz).
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity drive_sound is
  generic (
    G_TICK  : positive := 591;                    -- clocks per sample (28.36 MHz / 48 kHz)
    G_STEP  : positive := 256;                    -- samples between two head steps (5.3 ms)
    G_MIN   : positive := 14;                     -- shortest buzz of a track change (steps)
    G_KICK  : positive := 9000;                   -- strength of a head step
    G_KNOCKS : positive := 3;                     -- knocks at track 0
    G_KNOCK_GAP : positive := 1440;               -- samples between two knocks (30 ms)
    G_KNOCK  : positive := 16000                  -- strength of a knock
  );
  port (
    clk_i   : in  std_logic;
    rst_i   : in  std_logic;
    pause_i : in  std_logic;                      -- freezes the sound
    level_i : in  std_logic_vector(1 downto 0);   -- 0 off, 1 low, 2 high
    wr_i    : in  std_logic;                      -- disk access with steps_i(6:0) head steps
    steps_i : in  std_logic_vector(7 downto 0);   -- bit 7: the head returns to track 0
    l_i     : in  std_logic_vector(15 downto 0);  -- signed
    r_i     : in  std_logic_vector(15 downto 0);
    l_o     : out std_logic_vector(15 downto 0) := (others => '0');
    r_o     : out std_logic_vector(15 downto 0) := (others => '0')
  );
end entity drive_sound;

architecture rtl of drive_sound is
  constant C_MAX_STEPS : natural := 40;
  signal div     : natural range 0 to G_TICK - 1 := 0;
  signal tick    : std_logic := '0';
  signal pending : natural range 0 to C_MAX_STEPS := 0;
  signal gap     : natural range 0 to G_KNOCK_GAP - 1 := 0;
  signal knocks  : natural range 0 to G_KNOCKS := 0;         -- after the pending steps
  signal heavy   : std_logic := '0';                         -- resonator tuned to the knock
  signal lfsr    : std_logic_vector(16 downto 0) := (0 => '1', others => '0');
  signal low, band : signed(17 downto 0) := (others => '0'); -- resonator, 950 Hz, knock 1900 Hz and short
  signal burst   : unsigned(11 downto 0) := (others => '0'); -- noise level of a step
  signal click   : signed(17 downto 0) := (others => '0');
  signal snd     : signed(15 downto 0) := (others => '0');

  function sat16(v : signed) return signed is
  begin
    if v > 32767 then return to_signed(32767, 16);
    elsif v < -32768 then return to_signed(-32768, 16);
    else return resize(v, 16);
    end if;
  end function;
begin

  process (clk_i)
    variable steps : natural range 0 to 127;
    variable kick  : signed(17 downto 0);
    variable b     : signed(17 downto 0);
  begin
    if rising_edge(clk_i) then
      tick <= '0';
      if div = G_TICK - 1 then
        div  <= 0;
        tick <= not pause_i;
      else
        div <= div + 1;
      end if;

      if tick = '1' then
        lfsr <= lfsr(15 downto 0) & (lfsr(16) xor lfsr(13));
        kick := (others => '0');
        if burst >= 32 then burst <= burst - shift_right(burst, 5); else burst <= (others => '0'); end if;
        if gap /= 0 then
          gap <= gap - 1;
        elsif pending /= 0 then
          gap     <= G_STEP - 1;
          pending <= pending - 1;
          kick    := to_signed(G_KICK, 18);
          burst   <= (others => '1');
          heavy   <= '0';
        elsif knocks /= 0 then
          gap     <= G_KNOCK_GAP - 1;
          knocks  <= knocks - 1;
          kick    := to_signed(G_KNOCK, 18);
          burst   <= (others => '1');
          heavy   <= '1';
        end if;
        if heavy = '1' then
          b   := band - shift_right(low, 2) - shift_right(band, 3) + kick;
          low <= low + shift_right(b, 2);
        else
          b   := band - shift_right(low, 3) - shift_right(band, 6) + kick;
          low <= low + shift_right(b, 3);
        end if;
        band <= b;
        if lfsr(16) = '1' then
          click <= band + signed(resize(burst(11 downto 2), 18));
        else
          click <= band - signed(resize(burst(11 downto 2), 18));
        end if;
      end if;

      -- a new access may arrive at any clock
      if wr_i = '1' then
        steps := to_integer(unsigned(steps_i(6 downto 0)));
        if steps /= 0 and steps < G_MIN then steps := G_MIN; end if;
        if steps_i(7) = '1' then
          knocks <= G_KNOCKS;
        elsif steps /= 0 then
          knocks <= 0;                            -- the head already leaves track 0 again
        end if;
        if steps + pending > C_MAX_STEPS then
          pending <= C_MAX_STEPS;
        elsif steps /= 0 then
          pending <= pending + steps;
        end if;
      end if;

      case level_i is
        when "00"   => snd <= (others => '0');
        when "01"   => snd <= sat16(shift_right(click, 2));
        when others => snd <= sat16(click);
      end case;
      l_o <= std_logic_vector(sat16(resize(signed(l_i), 17) + resize(snd, 17)));
      r_o <= std_logic_vector(sat16(resize(signed(r_i), 17) + resize(snd, 17)));

      if rst_i = '1' then
        pending <= 0;
        gap     <= 0;
        knocks  <= 0;
        heavy   <= '0';
        low     <= (others => '0');
        band    <= (others => '0');
        burst   <= (others => '0');
        click   <= (others => '0');
      end if;
    end if;
  end process;

end architecture rtl;
