-- Atari picture to VGA and HDMI, locked to the input sync (no frame buffer).
--   31 kHz: every Atari line is shown twice, one line later (912 x 624 raster, 720 x 576 active)
--   15 kHz: every line once, one line later, with composite sync (VGA connector, rgbs_i = 1)
-- Both pictures can have the OSD on top.
--
-- Two input lines are stored; "bank" is the one being written. An input line and the pair of
-- output lines shown during it start together, so output line 2n + half belongs to input line n
-- and shows the stored line n - 1.
--
-- Pipeline (stage = clocks after the position counters):
--   0 counters, RAM address   1 RAM data   3 RAM data and OSD layer   4 colours   5 VGA mux
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;
use work.osd_rom_pkg.all;

entity video_a8 is
  generic (
    G_X0    : natural := 160;           -- input sample (2 clocks) shown at x = 0
    G_OY_VS : natural := 580;           -- output line at the first input line after VSYNC rises
    G_VIC   : natural := 0              -- video code in the AVI InfoFrame
  );
  port (
    clk_i       : in  std_logic;
    clk_ser_i   : in  std_logic;
    rst_i       : in  std_logic;        -- asynchronous
    rgb_i       : in  t_rgb24;
    hs_i        : in  std_logic;
    vs_i        : in  std_logic;
    blank_i     : in  std_logic;
    scanlines_i : in  std_logic := '0';
    rgbs_i      : in  std_logic := '0';
    osd_en_i    : in  std_logic := '0';
    osd_a_o     : out std_logic_vector(8 downto 0);
    osd_d_i     : in  std_logic_vector(7 downto 0) := x"20";
    osd15_a_o   : out std_logic_vector(8 downto 0);
    osd15_d_i   : in  std_logic_vector(7 downto 0) := x"20";
    aud_l_i     : in  std_logic_vector(15 downto 0) := (others => '0');
    aud_r_i     : in  std_logic_vector(15 downto 0) := (others => '0');
    vga_rgb_o   : out t_rgb24;
    vga_hs_n_o  : out std_logic;
    vga_vs_n_o  : out std_logic;
    de_o        : out std_logic;        -- 31 kHz picture, same clock as vga_rgb_o
    hx_o        : out unsigned(9 downto 0);
    oy_o        : out unsigned(9 downto 0);
    tmds_o      : out std_logic_vector(29 downto 0);
    hdmi_p_o    : out std_logic_vector(3 downto 0);
    hdmi_n_o    : out std_logic_vector(3 downto 0)
  );
end entity video_a8;

architecture rtl of video_a8 is

  constant C_LINE   : natural := 1824;  -- clocks per input line
  constant C_HTOTAL : natural := 912;   -- also input samples per line
  constant C_VTOTAL : natural := 624;
  constant C_WIDTH  : natural := 720;
  constant C_HEIGHT : natural := 576;
  constant C_HS     : natural := 732;
  constant C_HS_LEN : natural := 64;
  constant C_VS     : natural := 581;
  constant C_VS_LEN : natural := 5;

  subtype t_pos is unsigned(9 downto 0);
  type t_pos_pipe is array (natural range <>) of t_pos;
  type t_rgb_pipe is array (natural range <>) of t_rgb24;

  signal arst_n, rst : std_logic;

  -- input registers: index = age in clocks - 1
  signal hs_q, vs_q : std_logic_vector(5 downto 0) := (others => '0');
  signal rgb_q      : t_rgb_pipe(0 to 1) := (others => (others => '0'));

  signal line_pos   : unsigned(10 downto 0) := (others => '0');  -- clocks in the input line
  signal hx, oy     : t_pos := (others => '0');                  -- output raster
  signal vs_wait    : std_logic := '0';
  signal bank       : std_logic := '0';
  signal bank_show  : std_logic := '0';                          -- shown by the 31 kHz picture
  signal wx         : t_pos := to_unsigned(C_WIDTH, 10);         -- input pixel, 720 = none
  signal y15        : unsigned(8 downto 0) := (others => '0');

  signal store_we   : std_logic;
  signal store_a    : unsigned(10 downto 0);
  signal q15, q31, q15_d, q31_d1, q31_d2 : t_rgb24 := (others => '0');

  signal hx_p, oy_p : t_pos_pipe(1 to 5) := (others => (others => '0'));
  signal vis15      : std_logic_vector(1 to 3) := (others => '0');

  type t_font_rom is array (0 to 511) of std_logic_vector(7 downto 0);
  function copy_font return t_font_rom is
    variable f : t_font_rom;
  begin
    for i in f'range loop f(i) := OSD_FONT(i); end loop;
    return f;
  end function;
  signal font : t_font_rom := copy_font;                         -- never written: block ROM
  attribute rom_style : string;
  attribute rom_style of font : signal is "block";
  signal font_a31, font_a15   : std_logic_vector(8 downto 0);
  signal font_d31, font_d15   : std_logic_vector(7 downto 0) := (others => '0');
  signal layer31, layer15     : std_logic_vector(1 downto 0);

  signal dim                  : std_logic := '0';
  signal rgb31, rgb15         : t_rgb24 := (others => '0');
  signal hs31_n, vs31_n       : std_logic := '1';

  function colour (layer : std_logic_vector(1 downto 0); picture : t_rgb24) return t_rgb24 is
  begin
    case layer is
      when "01"   => return x"7088D8";
      when "10"   => return x"101850";
      when "11"   => return x"F0F0E0";
      when others => return picture;
    end case;
  end function;

begin

  arst_n <= not rst_i;
  reset : entity work.reset_sync
    port map (clk_i => clk_i, arst_n_i => arst_n, rst_o => rst);

  ---------------------------------------------------------------- position counters
  process (clk_i)
    variable hs_rise, vs_rise, new_line, next_oy : boolean;
    variable y      : t_pos;
    variable sample : natural range 0 to C_HTOTAL;
  begin
    if rising_edge(clk_i) then
      hs_q  <= hs_q(4 downto 0) & hs_i;
      vs_q  <= vs_q(4 downto 0) & vs_i;
      if blank_i = '1' then rgb_q(0) <= (others => '0'); else rgb_q(0) <= rgb_i; end if;
      rgb_q(1) <= rgb_q(0);

      hs_rise  := hs_q(1 downto 0) = "01";
      vs_rise  := vs_q(1 downto 0) = "01";
      new_line := hs_rise or line_pos = C_LINE - 1;
      -- HSYNC just after a free-running line start corrects the position, not the line number
      next_oy  := hx = C_HTOTAL - 1 or (hs_rise and line_pos >= 64);

      if vs_rise then vs_wait <= '1'; end if;

      y := oy;
      if new_line and (vs_rise or vs_wait = '1') then
        y       := to_unsigned(G_OY_VS, 10);
        vs_wait <= '0';
      elsif next_oy then
        if oy = C_VTOTAL - 1 then y := (others => '0'); else y := oy + 1; end if;
      end if;
      oy <= y;

      if new_line then
        line_pos  <= (others => '0');
        hx        <= (others => '0');
        bank_show <= bank;
        sample    := 0;
      else
        line_pos <= line_pos + 1;
        if hx = C_HTOTAL - 1 then hx <= (others => '0'); else hx <= hx + 1; end if;
        sample := to_integer(line_pos(10 downto 1)) + 1;
      end if;

      -- input window; changes together with the sample number
      if new_line or line_pos(0) = '1' then
        if sample = G_X0 then
          wx   <= (others => '0');
          bank <= not bank;
          y15  <= y(9 downto 1);
        elsif wx /= C_WIDTH then
          wx <= wx + 1;
        end if;
      end if;

      if rst = '1' then
        line_pos <= (others => '0');
        hx       <= (others => '0');
        oy       <= (others => '0');
        wx       <= to_unsigned(C_WIDTH, 10);
        vs_wait  <= '0';
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- line memory
  -- even clocks write, odd clocks read the same pixel of the previous line
  store_we <= '1' when line_pos(0) = '0' and wx /= C_WIDTH else '0';
  store_a  <= (bank xor line_pos(0)) & wx;

  store : entity work.line_store
    port map (clk_i => clk_i,
              a_we_i => store_we, a_a_i => store_a, a_d_i => rgb_q(1), a_q_o => q15,
              b_a_i => bank_show & hx, b_q_o => q31);

  ---------------------------------------------------------------- OSD
  overlay31 : entity work.osd_overlay
    port map (clk_i => clk_i, en_i => osd_en_i, x_i => hx, y_i => oy,
              scr_a_o => osd_a_o, scr_d_i => osd_d_i,
              font_a_o => font_a31, font_d_i => font_d31, layer_o => layer31);

  overlay15 : entity work.osd_overlay
    port map (clk_i => clk_i, en_i => osd_en_i, x_i => wx, y_i => y15 & '0',
              scr_a_o => osd15_a_o, scr_d_i => osd15_d_i,
              font_a_o => font_a15, font_d_i => font_d15, layer_o => layer15);

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      font_d31 <= font(to_integer(unsigned(font_a31)));
      font_d15 <= font(to_integer(unsigned(font_a15)));
    end if;
  end process;

  ---------------------------------------------------------------- colours and syncs
  process (clk_i)
    variable picture : t_rgb24;
  begin
    if rising_edge(clk_i) then
      hx_p <= hx & hx_p(1 to 4);
      oy_p <= oy & oy_p(1 to 4);

      q31_d1 <= q31;
      q31_d2 <= q31_d1;
      -- the setting of a whole output line
      if hx_p(3) = C_HTOTAL - 1 then dim <= scanlines_i; end if;
      picture := q31_d2;
      if dim = '1' and oy_p(3)(0) = '1' then
        picture := '0' & q31_d2(23 downto 17) & '0' & q31_d2(15 downto 9) & '0' & q31_d2(7 downto 1);
      end if;
      if hx_p(3) < C_WIDTH and oy_p(3) < C_HEIGHT then
        rgb31 <= colour(layer31, picture);
      else
        rgb31 <= (others => '0');
      end if;
      if hx_p(3) >= C_HS and hx_p(3) < C_HS + C_HS_LEN then hs31_n <= '0'; else hs31_n <= '1'; end if;
      if hx_p(3) = C_HS then
        if oy_p(3) >= C_VS and oy_p(3) < C_VS + C_VS_LEN then vs31_n <= '0'; else vs31_n <= '1'; end if;
      end if;

      vis15 <= '0' & vis15(1 to 2);
      if wx < C_WIDTH and y15 < C_HEIGHT / 2 then vis15(1) <= '1'; end if;
      q15_d <= q15;
      if vis15(3) = '1' then rgb15 <= colour(layer15, q15_d); else rgb15 <= (others => '0'); end if;

      if rgbs_i = '1' then
        vga_rgb_o  <= rgb15;
        vga_hs_n_o <= not (hs_q(5) xor vs_q(5));
        vga_vs_n_o <= not vs_q(5);
      else
        vga_rgb_o  <= rgb31;
        vga_hs_n_o <= hs31_n;
        vga_vs_n_o <= vs31_n;
      end if;
      if hx_p(4) < C_WIDTH and oy_p(4) < C_HEIGHT then de_o <= '1'; else de_o <= '0'; end if;
    end if;
  end process;

  hx_o <= hx_p(5);
  oy_o <= oy_p(5);

  ---------------------------------------------------------------- HDMI
  hdmi : entity work.hdmi_tx
    generic map (G_VIC => G_VIC)
    port map (
      clk_i => clk_i, clk_ser_i => clk_ser_i, rst_i => rst,
      x_i => hx_p(4), y_i => oy_p(4), rgb_i => rgb31, hs_n_i => hs31_n, vs_n_i => vs31_n,
      aud_l_i => aud_l_i, aud_r_i => aud_r_i,
      tmds_o => tmds_o, hdmi_p_o => hdmi_p_o, hdmi_n_o => hdmi_n_o);

end architecture rtl;
