-- Soft mute for the stereo sound: fades to silence while mute_i = '1' and back afterwards.
-- The OSD menu stops the Atari CPU but not POKEY, which would hold its last tone.
-- A complete fade takes 256 * G_STEP clocks (about 10 ms), so that no click is heard.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity audio_mute is
  generic (G_STEP : positive := 1108);          -- clocks per gain step
  port (
    clk_i  : in  std_logic;
    rst_i  : in  std_logic;
    mute_i : in  std_logic;
    l_i    : in  std_logic_vector(15 downto 0); -- signed
    r_i    : in  std_logic_vector(15 downto 0);
    l_o    : out std_logic_vector(15 downto 0) := (others => '0');
    r_o    : out std_logic_vector(15 downto 0) := (others => '0')
  );
end entity audio_mute;

architecture rtl of audio_mute is
  signal timer  : natural range 0 to G_STEP - 1 := 0;
  signal gain   : unsigned(8 downto 0) := (others => '0');   -- 0 .. 256 = full level
  signal pl, pr : signed(25 downto 0) := (others => '0');
begin

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      if timer = G_STEP - 1 then
        timer <= 0;
        if mute_i = '1' then
          if gain /= 0 then gain <= gain - 1; end if;
        elsif gain /= 256 then
          gain <= gain + 1;
        end if;
      else
        timer <= timer + 1;
      end if;

      pl  <= signed(l_i) * signed('0' & gain);
      pr  <= signed(r_i) * signed('0' & gain);
      l_o <= std_logic_vector(pl(23 downto 8));
      r_o <= std_logic_vector(pr(23 downto 8));

      if rst_i = '1' then
        timer <= 0;
        gain  <= (others => '0');
      end if;
    end if;
  end process;

end architecture rtl;
