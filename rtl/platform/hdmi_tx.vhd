-- HDMI transmitter for the 912 x 624 raster with 720 x 576 active pixels: period scheduling,
-- packets, TMDS coding and serialisers.
--
--   x 0-719    video (lines 0-575)      x 740-741  leading guard band of the data island
--   x 732-739  data island preamble     x 742-805  two packets
--   x 902-909  video preamble           x 806-807  trailing guard band
--   x 910-911  video guard band         everything else: control period
-- Every line has a data island; the preamble and guard band of the video only exist before
-- active lines. The control periods are 20 and at least 102 characters long.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;
use work.tmds_pkg.all;

entity hdmi_tx is
  generic (
    G_VIC : natural := 0
  );
  port (
    clk_i     : in  std_logic;
    clk_ser_i : in  std_logic;
    rst_i     : in  std_logic;                       -- synchronous to clk_i
    x_i       : in  unsigned(9 downto 0);
    y_i       : in  unsigned(9 downto 0);
    rgb_i     : in  t_rgb24;
    hs_n_i    : in  std_logic;
    vs_n_i    : in  std_logic;
    aud_l_i   : in  std_logic_vector(15 downto 0);
    aud_r_i   : in  std_logic_vector(15 downto 0);
    tmds_o    : out std_logic_vector(29 downto 0);   -- channel 2, 1, 0
    hdmi_p_o  : out std_logic_vector(3 downto 0);
    hdmi_n_o  : out std_logic_vector(3 downto 0)
  );
end entity hdmi_tx;

architecture rtl of hdmi_tx is
  type t_mode3 is array (0 to 2) of t_tmds_mode;
  type t_data3 is array (0 to 2) of std_logic_vector(7 downto 0);
  signal mode : t_mode3 := (others => TM_CONTROL);
  signal data : t_data3 := (others => (others => '0'));
  signal symbols : std_logic_vector(39 downto 0);

  signal pcm_valid, acr, acr_long : std_logic;
  signal pcm_l, pcm_r             : std_logic_vector(15 downto 0);
  signal load, info, run          : std_logic;
  signal header                   : std_logic;
  signal even, odd                : std_logic_vector(3 downto 0);
begin

  resampler : entity work.audio_resampler48
    port map (
      clk_i => clk_i, rst_i => rst_i, l_i => aud_l_i, r_i => aud_r_i,
      valid_o => pcm_valid, l_o => pcm_l, r_o => pcm_r, acr_o => acr, acr_long_o => acr_long);

  load <= '1' when x_i = 720 else '0';
  info <= '1' when x_i = 0 and y_i = 590 else '0';
  run  <= '1' when x_i >= 742 and x_i <= 805 else '0';

  packets : entity work.hdmi_packets
    generic map (G_VIC => G_VIC)
    port map (
      clk_i => clk_i, rst_i => rst_i,
      valid_i => pcm_valid, l_i => pcm_l, r_i => pcm_r, acr_i => acr, acr_long_i => acr_long,
      info_i => info, load_i => load, run_i => run,
      header_o => header, even_o => even, odd_o => odd);

  process (clk_i)
    variable sync        : std_logic_vector(1 downto 0);
    variable next_active : boolean;
  begin
    if rising_edge(clk_i) then
      sync        := vs_n_i & hs_n_i;
      next_active := y_i < 575 or y_i = 623;

      -- control period without preamble
      mode    <= (others => TM_CONTROL);
      data    <= (others => (others => '0'));
      data(0) <= "000000" & sync;

      if x_i < 720 and y_i < 576 then
        mode    <= (others => TM_VIDEO);
        data(0) <= rgb_i(7 downto 0);
        data(1) <= rgb_i(15 downto 8);
        data(2) <= rgb_i(23 downto 16);
      elsif x_i >= 732 and x_i <= 739 then
        data(1) <= x"01";                             -- CTL0
        data(2) <= x"01";                             -- CTL2
      elsif x_i >= 740 and x_i <= 807 then
        mode(0) <= TM_TERC4;
        if run = '1' then
          mode    <= (others => TM_TERC4);
          data(0) <= "00001" & header & sync;
          if x_i = 742 then data(0)(3) <= '0'; end if;
          data(1) <= "0000" & even;
          data(2) <= "0000" & odd;
        else
          mode(1) <= TM_GUARD;
          mode(2) <= TM_GUARD;
          data(0) <= "000011" & sync;
        end if;
      elsif next_active and x_i >= 902 and x_i <= 909 then
        data(1) <= x"01";                             -- CTL0
      elsif next_active and x_i >= 910 then
        -- channels 0 and 2 use 1011001100, which is TERC4 code 8
        mode    <= (0 => TM_TERC4, 1 => TM_GUARD, 2 => TM_TERC4);
        data(0) <= x"08";
        data(2) <= x"08";
      end if;
    end if;
  end process;

  channels : for c in 0 to 2 generate
    coder : entity work.tmds_channel
      port map (clk_i => clk_i, mode_i => mode(c), data_i => data(c),
                sym_o => symbols(10 * c + 9 downto 10 * c));
  end generate;

  symbols(39 downto 30) <= "1111100000";              -- clock: 5 bits low, 5 bits high
  tmds_o <= symbols(29 downto 0);

  lanes : for c in 0 to 3 generate
    ser : entity work.tmds_serializer
      port map (clk_i => clk_i, clk_ser_i => clk_ser_i, rst_i => rst_i,
                sym_i => symbols(10 * c + 9 downto 10 * c), p_o => hdmi_p_o(c), n_o => hdmi_n_o(c));
  end generate;

end architecture rtl;
