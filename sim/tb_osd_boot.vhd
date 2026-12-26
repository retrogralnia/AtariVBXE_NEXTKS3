-- ============================================================================
-- tb_osd_boot: OSD processor with the real firmware, a simple SRAM and the SD card
-- model, without the Atari and the picture (much faster than tb_atari_boot).
--   * power-up: ROMs copied to the SRAM, SETUP.CFG, Atari released
--   * F12 opens the menu, ENTER on D1 shows the file list, GAME.ATR is loaded into D1
-- Card image (FAT32) from the project root:
--   python sim/mk_sd_image.py build/sim/fat32.img
-- SPDX-License-Identifier: GPL-3.0-or-later
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;
use work.boot_rom_pkg.all;

entity tb_osd_boot is
  generic (G_IMG : string := "build/sim/fat32.img");
end entity;

architecture sim of tb_osd_boot is
  constant T : time := 35.262 ns;
  signal clk : std_logic := '0';
  signal rst : std_logic := '1';
  signal nav : std_logic_vector(15 downto 0) := (others => '0');
  signal osd_on, atari_rst : std_logic;
  signal scr_a : std_logic_vector(8 downto 0) := (others => '0');
  signal scr_d : std_logic_vector(7 downto 0);
  signal cs_n, cs1_n, sclk, mosi, miso, miso1 : std_logic;
  signal req, we, ack : std_logic := '0';
  signal addr : std_logic_vector(21 downto 0);
  signal wdata, rdata : std_logic_vector(7 downto 0) := x"00";
  signal probe_a : natural range 0 to 2**22 - 1 := 0;
  signal probe_d : natural range 0 to 255;
  signal reads : natural;
  signal done : boolean := false;
begin
  clk <= not clk after T / 2 when not done;
  rst <= '0' after 20 * T;
  miso1 <= '1' when cs_n = '1' else miso;

  dut : entity work.osd_a8
    port map (
      clk_i => clk, rst_i => rst, zx_keys_i => (others => '0'), joy_l_i => (others => '0'),
      joy_r_i => (others => '0'), btn_drive_i => '0', btn_nmi_i => '0', cold_req_i => '0',
      pad_start_i => '0', ps2_nav_i => nav, osd_on_o => osd_on, atari_rst_o => atari_rst,
      joy_swap_o => open, to_next_o => open, scanlines_o => open, pause_o => open, warm_rst_o => open,
      cfg0_o => open, cfg1_o => open, cfg2_o => open, speed_o => open, cart1_o => open, cart2_o => open,
      pal_rgb_o => open, pal_idx_o => open, pal_col_o => open,
      scr_a_i => scr_a, scr_d_o => scr_d, scr2_a_i => (others => '0'), scr2_d_o => open,
      sd_cs_n_o => cs_n, sd_cs1_n_o => cs1_n, sd_sclk_o => sclk, sd_mosi_o => mosi, sd_miso_i => miso1,
      mem_req_o => req, mem_we_o => we, mem_addr_o => addr, mem_wdata_o => wdata, mem_rdata_i => rdata,
      mem_ack_i => ack, uart_addr_o => open, uart_en_o => open, uart_wr_o => open, uart_wdata_o => open,
      uart_rdata_i => x"0100", tape_data_o => open, tape_wr_o => open, tape_reset_o => open,
      tape_empty_i => '1', tape_full_i => '0', tape_motor_i => '0');

  card : entity work.sd_card_model
    generic map (G_IMG => G_IMG)
    port map (cs_n_i => cs_n, sclk_i => sclk, mosi_i => mosi, miso_o => miso, reads_o => reads);

  -- SRAM: a few clocks per access
  sram : process (clk)
    type t_mem is array (0 to 2**22 - 1) of natural range 0 to 255;
    type p_mem is access t_mem;
    variable mem : p_mem := new t_mem'(others => 170);
    variable n : natural := 0;
  begin
    if rising_edge(clk) then
      ack <= '0';
      if req = '1' and ack = '0' then
        n := n + 1;
        if n = 3 then
          n := 0; ack <= '1';
          if we = '1' then mem(to_integer(unsigned(addr))) := to_integer(unsigned(wdata));
          else rdata <= std_logic_vector(to_unsigned(mem(to_integer(unsigned(addr))), 8)); end if;
        end if;
      end if;
      probe_d <= mem(probe_a);
    end if;
  end process;

  main : process
    variable errors : natural := 0;
    procedure check(ok : boolean; what : string) is
    begin
      if ok then report "ok   " & what;
      else report "FAIL " & what severity error; errors := errors + 1; end if;
    end procedure;
    procedure screen is
      variable l : string(1 to 32);
      variable c : natural;
    begin
      for r in 0 to 15 loop
        for x in 0 to 31 loop
          scr_a <= std_logic_vector(to_unsigned(32 * r + x, 9));
          wait for T;
          c := to_integer(unsigned(scr_d(5 downto 0)));
          if c < 32 then c := c + 64; end if;
          if scr_d(7) = '1' and c >= 65 and c <= 90 then c := c + 32; end if;
          l(x + 1) := character'val(c);
        end loop;
        report "|" & l & "|";
      end loop;
    end procedure;
    procedure press(b : natural) is
    begin
      nav(b) <= '1'; wait for 45 ms;
      nav(b) <= '0'; wait for 45 ms;
    end procedure;
    procedure compare(sram_at, rom_at, n : natural; what : string) is
      variable bad : natural := 0;
    begin
      for i in 0 to n - 1 loop
        probe_a <= sram_at + i;
        wait until rising_edge(clk); wait until rising_edge(clk); wait for 1 ns;
        if probe_d /= to_integer(unsigned(BOOT_ROM(rom_at + i))) then bad := bad + 1; end if;
      end loop;
      check(bad = 0, what & ", wrong bytes: " & integer'image(bad));
    end procedure;
  begin
    wait until rst = '0';
    if atari_rst /= '0' then wait until atari_rst = '0' for 1500 ms; end if;
    check(atari_rst = '0', "Atari released at " & time'image(now) & ", sectors read: " & integer'image(reads));
    compare(16#114000#, 0, 16384, "AltirraOS in the SRAM");
    compare(16#110000#, 16#4000#, 8192, "BASIC in the SRAM");
    press(7);                                             -- F12
    check(osd_on = '1', "F12 opens the menu");
    screen;
    press(4);                                             -- ENTER: list of D1 (cursor starts there)
    wait for 100 ms;
    screen;
    press(1); press(1); press(4);                         -- <EJECT>, ../, GAME.ATR
    wait for 150 ms;
    screen;
    probe_a <= 16#300000#; wait for 3 * T;
    check(probe_d = 16#96#, "ATR header in the SRAM of D1");
    probe_a <= 16#300000# + 16 + 39 * 128 + 5; wait for 3 * T;
    check(probe_d = (39 * 7 + 39 * 128 + 5) mod 256, "ATR: byte of the last sector");
    if errors = 0 then report "TB_OSD_BOOT: PASS"; else report "TB_OSD_BOOT: FAIL" severity error; end if;
    done <= true;
    std.env.finish;
  end process;
end architecture;
