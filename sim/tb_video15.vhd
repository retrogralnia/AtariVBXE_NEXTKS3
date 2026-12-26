-- ============================================================================
-- tb_video15: RGBS path of video_a8 (VGA connector, 15 kHz, composite sync)
--   Atari timing: line = 1824 clk_sys, HSYNC 128 clk, frame = 312 lines, VSYNC 3 lines.
--   Input pixel = line number (bits 23:16) & position in the line (bits 15:0).
--   Checks: HSYNC pin period 1824 clk outside VSYNC, inverted pulses during VSYNC,
--   VSYNC pin low for 3 lines per frame of 312 lines, every visible pixel = line n-1
--   at a constant offset from its input position (one sample per 2 clk); rgbs_i = '0': 31 kHz HSYNC (912 clk).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity tb_video15 is
end entity;

architecture sim of tb_video15 is
  constant T : time := 35 ns;
  signal clk, clk_ser : std_logic := '0';
  signal rst  : std_logic := '1';
  signal done : boolean := false;
  signal rgb  : t_rgb24 := (others => '0');
  signal hs, vs, blank : std_logic := '0';
  signal rgbs : std_logic := '1';
  signal vga_rgb : t_rgb24;
  signal vga_hs_n, vga_vs_n : std_logic;
  signal x    : natural := 0;          -- position in the Atari line
  signal ln   : natural := 0;          -- Atari line 0..311
  signal nl   : natural := 0;          -- line count (all frames)
begin
  clk <= not clk after T / 2 when not done;
  clk_ser <= not clk_ser after T / 10 when not done;

  dut : entity work.video_a8
    port map (
      clk_i => clk, clk_ser_i => clk_ser, rst_i => rst,
      rgb_i => rgb, hs_i => hs, vs_i => vs, blank_i => blank, rgbs_i => rgbs,
      osd_en_i => '0', osd_a_o => open, osd_d_i => x"20", osd15_a_o => open, osd15_d_i => x"20",
      vga_rgb_o => vga_rgb, vga_hs_n_o => vga_hs_n, vga_vs_n_o => vga_vs_n,
      de_o => open, hx_o => open, oy_o => open, tmds_o => open, hdmi_p_o => open, hdmi_n_o => open);

  -- Atari video source
  process (clk)
  begin
    if rising_edge(clk) then
      if x = 1823 then
        x <= 0;
        nl <= nl + 1;
        if ln = 311 then ln <= 0; else ln <= ln + 1; end if;
      else
        x <= x + 1;
      end if;
    end if;
  end process;
  hs    <= '1' when x < 128 else '0';
  vs    <= '1' when ln >= 270 and ln < 273 else '0';
  blank <= '1' when x < 220 else '0';
  rgb   <= std_logic_vector(to_unsigned(nl mod 256, 8)) & std_logic_vector(to_unsigned(x, 16));

  process
    variable last_f, n_h, n_inv, n_pix, n_bad, vs_lines, frames : natural := 0;
    variable cyc : natural := 0;
    variable off : integer := -100000;
    variable hs_q, vs_q : std_logic := '1';
    variable vlen : natural := 0;
    variable l, px : integer;
    variable bad_h : natural := 0;
  begin
    rst <= '1';
    for i in 1 to 20 loop wait until rising_edge(clk); end loop;
    rst <= '0';
    -- 15 kHz: 3 frames
    for i in 1 to 3 * 312 * 1824 loop
      wait until rising_edge(clk);
      cyc := cyc + 1;
      if nl >= 4 then
        -- HSYNC pin: falling edges outside VSYNC every 1824 clk
        if hs_q = '1' and vga_hs_n = '0' and vga_vs_n = '1' then
          if last_f /= 0 and cyc - last_f /= 1824 and cyc - last_f < 4000 then bad_h := bad_h + 1; end if;
          last_f := cyc; n_h := n_h + 1;
        end if;
        -- inverted pulse during VSYNC: middle of the HSYNC pulse -> pin high
        if vga_vs_n = '0' and x = 64 then
          if vga_hs_n = '1' then n_inv := n_inv + 1; else bad_h := bad_h + 1; end if;
        end if;
        -- VSYNC pin length
        if vga_vs_n = '0' then vlen := vlen + 1; end if;
        if vs_q = '0' and vga_vs_n = '1' then
          if vlen /= 3 * 1824 then
            report "VSYNC length " & integer'image(vlen) severity error;
            n_bad := n_bad + 1;
          end if;
          vlen := 0; frames := frames + 1;
        end if;
        -- picture: line n-1, constant offset
        if vga_rgb /= x"000000" then
          l  := to_integer(unsigned(vga_rgb(23 downto 16)));
          px := to_integer(unsigned(vga_rgb(15 downto 0)));
          if l /= (nl - 1) mod 256 then
            if n_bad < 5 then report "line " & integer'image(l) & " nl " & integer'image(nl) & " x " & integer'image(x) & " px " & integer'image(px); end if;
            n_bad := n_bad + 1;
          end if;
          -- one sample per 2 clk: offset off - 1 .. off + 1
          if off = -100000 then off := x - px; end if;
          if abs (x - px - off) > 1 then
            if n_bad < 6 then report "diff " & integer'image(x - px) & " x " & integer'image(x); end if;
            n_bad := n_bad + 1;
          end if;
          n_pix := n_pix + 1;
        end if;
      end if;
      hs_q := vga_hs_n; vs_q := vga_vs_n;
    end loop;
    report "15k: hsync " & integer'image(n_h) & ", inverted " & integer'image(n_inv) &
           ", frames " & integer'image(frames) & ", pixels " & integer'image(n_pix) &
           ", offset " & integer'image(off) & ", errors " & integer'image(n_bad + bad_h);
    assert n_bad = 0 and bad_h = 0 and n_h > 800 and n_inv >= 6 and frames >= 2 and n_pix > 100000
      report "TB_VIDEO15: FAIL (15 kHz)" severity failure;
    -- 31 kHz: HSYNC every 912 clk
    rgbs <= '0';
    last_f := 0; bad_h := 0; n_h := 0;
    for i in 1 to 40 * 1824 loop
      wait until rising_edge(clk);
      cyc := cyc + 1;
      if hs_q = '1' and vga_hs_n = '0' then
        if last_f /= 0 and cyc - last_f /= 912 then bad_h := bad_h + 1; end if;
        last_f := cyc; n_h := n_h + 1;
      end if;
      hs_q := vga_hs_n;
    end loop;
    assert bad_h <= 1 and n_h > 70 report "TB_VIDEO15: FAIL (31 kHz)" severity failure;
    report "TB_VIDEO15: PASS";
    done <= true;
    wait;
  end process;
end architecture;
