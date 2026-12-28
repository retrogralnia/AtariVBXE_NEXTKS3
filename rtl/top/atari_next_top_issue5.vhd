-- Atari XL/XE + VBXE for the ZX Spectrum Next Issue 5 board: clocks, resets, buttons, joystick
-- mapping, OSD controller, Atari, video and audio outputs.
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- The port list and the idle levels of unused outputs are those of zxnext_top_issue5.vhd from
-- the official ZX Spectrum Next core, https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA,
-- GPL-3, Copyright 2025 Alvin Albrecht and Fabio Belavenuto.

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity atari_next_top_issue5 is
   generic (
      G_POKEYS   : integer := 2;
      G_SID      : boolean := false;
      G_PSG      : boolean := false;
      G_X0       : natural := 160;     -- picture position, see video_a8
      G_OY_VS    : natural := 580;
      G_VIC      : natural := 0;       -- HDMI video code, 0 = none
      G_POR_BITS : natural := 22       -- power-on reset: 2**G_POR_BITS clk_sys
   );
   port (
      -- Clocks
      clock_50_i        : in    std_logic;

      -- SRAM (IS61WV204816BLL-10BLI)
      ram_addr_o        : out   std_logic_vector(20 downto 0)  := (others => '0');
      ram_data_io       : inout std_logic_vector(15 downto 0)  := (others => 'Z');
      ram_lb_n_o        : out   std_logic                      := '1';
      ram_ub_n_o        : out   std_logic                      := '1';
      ram_oe_n_o        : out   std_logic                      := '1';
      ram_we_n_o        : out   std_logic                      := '1';
      ram_cs_n_o        : out   std_logic                      := '1';

      -- PS2
      ps2_clk_io        : inout std_logic                      := 'Z';
      ps2_data_io       : inout std_logic                      := 'Z';
      ps2_pin6_io       : inout std_logic                      := 'Z';  -- Mouse clock
      ps2_pin2_io       : inout std_logic                      := 'Z';  -- Mouse data

      -- SD Card
      sd_cs0_n_o        : out   std_logic                      := '1';
      sd_cs1_n_o        : out   std_logic                      := '1';
      sd_sclk_o         : out   std_logic                      := '0';
      sd_mosi_o         : out   std_logic                      := '0';
      sd_miso_i         : in    std_logic;

      -- Flash
      flash_cs_n_o      : out   std_logic                      := '1';
      flash_sclk_o      : out   std_logic                      := '0';
      flash_mosi_o      : out   std_logic                      := '0';
      flash_miso_i      : in    std_logic;
      flash_wp_o        : out   std_logic                      := '0';
      flash_hold_o      : out   std_logic                      := '1';

      -- Joystick
      joyp1_i           : in    std_logic;
      joyp2_i           : in    std_logic;
      joyp3_i           : in    std_logic;
      joyp4_i           : in    std_logic;
      joyp6_i           : in    std_logic;
      joyp7_o           : out   std_logic                      := '1';
      joyp9_i           : in    std_logic;
      joysel_o          : out   std_logic                      := '0';

      -- Audio
      audioext_l_o      : out   std_logic                      := '0';
      audioext_r_o      : out   std_logic                      := '0';
      audioint_o        : out   std_logic                      := '0';

      -- K7
      ear_port_i        : in    std_logic;
      mic_port_o        : out   std_logic                      := '0';

      -- Buttons
      btn_divmmc_n_i    : in    std_logic;
      btn_multiface_n_i : in    std_logic;
      btn_reset_n_i     : in    std_logic;

      -- Matrix keyboard
      keyb_row_o        : out   std_logic_vector( 7 downto 0)  := (others => 'Z');
      keyb_col_i        : in    std_logic_vector( 6 downto 0);

      -- Bus
      bus_rst_n_io      : inout std_logic                      := 'Z';
      bus_clk35_o       : out   std_logic                      := '1';
      bus_addr_o        : out   std_logic_vector(15 downto 0)  := (others => 'Z');
      bus_data_io       : inout std_logic_vector( 7 downto 0)  := (others => 'Z');
      bus_int_n_o       : out   std_logic                      := 'Z';
      bus_int_in_i      : in    std_logic;
      bus_nmi_n_i       : in    std_logic;
      bus_ramcs_io      : inout std_logic                      := 'Z';
      bus_romcs_i       : in    std_logic;
      bus_wait_n_i      : in    std_logic;
      bus_halt_n_o      : out   std_logic                      := '1';
      bus_iorq_n_o      : out   std_logic                      := '1';
      bus_m1_n_o        : out   std_logic                      := '1';
      bus_mreq_n_o      : out   std_logic                      := '1';
      bus_rd_n_io       : inout std_logic                      := '1';
      bus_wr_n_o        : out   std_logic                      := '1';
      bus_rfsh_n_o      : out   std_logic                      := '1';
      bus_busreq_n_i    : in    std_logic;
      bus_busack_n_o    : out   std_logic                      := '1';
      bus_iorqula_n_i   : in    std_logic;
      bus_y_o           : out   std_logic                      := '1';
      bus_p3_mtr_n_o    : out   std_logic                      := '1';
      bus_p3_drd_n_o    : out   std_logic                      := '1';
      bus_p3_dwr_n_o    : out   std_logic                      := '1';

      -- VGA
      rgb_r_o           : out   std_logic_vector(3 downto 0)   := (others => '0');   -- each bit carries double data rate bits N and N+4
      rgb_g_o           : out   std_logic_vector(3 downto 0)   := (others => '0');   -- each bit carries double data rate bits N and N+4
      rgb_b_o           : out   std_logic_vector(3 downto 0)   := (others => '0');   -- each bit carries double data rate bits N and N+4
      hsync_o           : out   std_logic                      := '1';
      vsync_o           : out   std_logic                      := '1';
      vgaclk_o          : out   std_logic                      := '1';    -- to ADV7125 clock highest 4-bits of rgb
      vgaclkn_o         : out   std_logic                      := '1';    -- to 74ALVC574 clock lowest 4-bits of rgb

      -- HDMI
      hdmi_p_o          : out   std_logic_vector(3 downto 0);
      hdmi_n_o          : out   std_logic_vector(3 downto 0);

      -- I2C (RTC and HDMI)
      i2c_scl_io        : inout std_logic                      := 'Z';
      i2c_sda_io        : inout std_logic                      := 'Z';

      -- ESP
      esp_gpio0_io      : inout std_logic                      := 'Z';
      esp_gpio2_io      : inout std_logic                      := 'Z';
      esp_rx_i          : in    std_logic;
      esp_tx_o          : out   std_logic                      := '1';
      esp_cts_n_o       : out   std_logic                      := '1';
      esp_rtr_n_i       : in    std_logic;

      -- PI GPIO
      accel_io          : inout std_logic_vector(27 downto 0)  := (others => 'Z');

      -- XADC Analog to Digital Conversion

      XADC_VP           : in    std_logic;
      XADC_VN           : in    std_logic;

      XADC_15P          : in    std_logic;
      XADC_15N          : in    std_logic;

      XADC_7P           : in    std_logic;
      XADC_7N           : in    std_logic;

      adc_control_o     : out   std_logic := 'Z';   -- J22 pin 3

      -- Vacant pins
      extras_o          : out   std_logic := 'Z';   -- J15 pin 9 (same position as issue 3)
      extras_2_io       : inout std_logic := 'Z';   -- J15 pin 21
      extras_3_io       : inout std_logic := 'Z'    -- J15 pin 22
   );
end entity atari_next_top_issue5;

architecture rtl of atari_next_top_issue5 is

  -- clocks and resets
  signal clk_sys, clk_mem, clk_cap, clk_ser, clk_icap, clk_ph : std_logic;
  signal locked, unlocked : std_logic;
  signal rst_sys   : std_logic;                       -- until the clocks are stable
  signal por_cnt   : unsigned(G_POR_BITS downto 0) := (others => '0');
  signal rst_por   : std_logic := '1';                -- until the board is stable as well

  -- buttons, '1' = pressed: 2 RESET, 1 NMI, 0 DRIVE
  signal btn_meta, btn : std_logic_vector(2 downto 0) := "000";
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of btn_meta : signal is "TRUE";
  attribute ASYNC_REG of btn      : signal is "TRUE";
  constant C_LONG_PRESS : natural := 2 * C_CLK_SYS_HZ;
  signal press_cnt : natural range 0 to C_LONG_PRESS := 0;
  signal btn_armed : std_logic := '0';                -- RESET was seen released
  signal reload    : std_logic := '0';
  signal cold_req, hot_cold : std_logic;

  -- keyboard and joysticks
  signal rows_n    : std_logic_vector(7 downto 0);
  signal zx_keys   : t_zx_keys;
  signal joy_l, joy_r : t_joy;                        -- as connected
  signal ext_l, ext_r : std_logic_vector(3 downto 0); -- 0 A, 1 C, 2 START, 3 pad
  signal player1, player2 : t_player;                 -- as the Atari sees them
  signal seen9     : std_logic_vector(1 downto 0) := "00"; -- pin 9 button of a plain joystick used, bit 0 = left
  signal pot_lines : std_logic_vector(3 downto 0);    -- POT3..POT0, '1' = high
  signal pad_start : std_logic;
  signal ps2_nav   : std_logic_vector(15 downto 0);


  -- OSD controller
  signal osd_on, atari_rst, joy_swap, to_next, scanlines, pause, warm_rst : std_logic;
  signal cfg0, cfg1, cfg2, cart1, cart2 : std_logic_vector(7 downto 0);
  signal speed     : std_logic_vector(5 downto 0);
  signal pal_rgb   : std_logic_vector(2 downto 0);
  signal pal_idx   : std_logic_vector(7 downto 0);
  signal pal_col   : std_logic_vector(6 downto 0);
  signal scr_a, scr2_a : std_logic_vector(8 downto 0);
  signal scr_d, scr2_d : std_logic_vector(7 downto 0);
  signal mem_req, mem_we, mem_ack : std_logic;
  signal mem_addr  : std_logic_vector(21 downto 0);
  signal mem_wdata, mem_rdata : std_logic_vector(7 downto 0);
  signal uart_addr : std_logic_vector(4 downto 0);
  signal uart_en, uart_wr : std_logic;
  signal uart_wdata : std_logic_vector(7 downto 0);
  signal uart_rdata : std_logic_vector(15 downto 0);
  signal tape_data : std_logic_vector(31 downto 0);
  signal tape_wr, tape_reset, tape_empty, tape_full, tape_motor : std_logic;

  -- video and audio
  signal rgb       : t_rgb24;
  signal vhs, vvs, vbl : std_logic;                   -- Atari sync and blank, active high
  signal vga_rgb   : t_rgb24;
  signal vga_hs_n, vga_vs_n : std_logic;
  signal snd_l, snd_r : std_logic_vector(15 downto 0);  -- sound of the Atari
  signal mix_l, mix_r : std_logic_vector(15 downto 0);  -- with the sound of the disk drive
  signal drive_wr     : std_logic;
  signal sio_fast     : std_logic_vector(7 downto 0);
  signal drive_steps  : std_logic_vector(7 downto 0);
  signal drive_rst    : std_logic;
  signal aud_l, aud_r : std_logic_vector(15 downto 0);  -- the same, silent while the menu is open
  signal aud_mono  : std_logic_vector(15 downto 0) := (others => '0');

begin

  ---------------------------------------------------------------------------------------------
  -- Clocks and resets
  ---------------------------------------------------------------------------------------------
  clocks_i : entity work.clocks_a8
    port map (
      clk50_i    => clock_50_i,
      clk_sys_o  => clk_sys,
      clk_mem_o  => clk_mem,
      clk_cap_o  => clk_cap,
      clk_ser_o  => clk_ser,
      clk_icap_o => clk_icap,
      clk_ph_o   => clk_ph,
      locked_o   => locked
    );
  unlocked <= not locked;

  rst_i0 : entity work.reset_sync
    port map (clk_i => clk_sys, arst_n_i => locked, rst_o => rst_sys);

  process (clk_sys)
  begin
    if rising_edge(clk_sys) then
      if rst_sys = '1' then
        por_cnt <= (others => '0');
      elsif por_cnt(G_POR_BITS) = '0' then
        por_cnt <= por_cnt + 1;
      end if;
      rst_por <= rst_sys or not por_cnt(G_POR_BITS);
    end if;
  end process;

  ---------------------------------------------------------------------------------------------
  -- Buttons; RESET held for two seconds returns to the ZX Next core
  ---------------------------------------------------------------------------------------------
  process (clk_sys)
  begin
    if rising_edge(clk_sys) then
      btn_meta <= not (btn_reset_n_i & btn_multiface_n_i & btn_divmmc_n_i);
      btn      <= btn_meta;

      if rst_por = '1' then
        btn_armed <= '0';
        press_cnt <= 0;
        reload    <= '0';
      else
        if btn(2) = '0' then
          btn_armed <= '1';
          press_cnt <= 0;
        elsif btn_armed = '1' and press_cnt /= C_LONG_PRESS then
          press_cnt <= press_cnt + 1;
        end if;
        if press_cnt = C_LONG_PRESS or to_next = '1' then
          reload <= '1';                              -- stays until the FPGA restarts
        end if;
      end if;
    end if;
  end process;

  cold_req <= btn(2) or hot_cold;

  reload_i : entity work.multiboot_reload
    port map (clk_i => clk_icap, trigger_i => reload);

  ---------------------------------------------------------------------------------------------
  -- Keyboard and joysticks
  ---------------------------------------------------------------------------------------------
  membrane_i : entity work.membrane_scan
    port map (
      clk_i   => clk_sys,
      rst_i   => rst_sys,
      col_i   => keyb_col_i,
      row_n_o => rows_n,
      keys_o  => zx_keys
    );

  rows : for r in rows_n'range generate
    keyb_row_o(r) <= '0' when rows_n(r) = '0' else 'Z';
  end generate;

  pads_i : entity work.mdpad_scan
    port map (
      clk_i    => clk_sys,
      joyp1_i  => joyp1_i,
      joyp2_i  => joyp2_i,
      joyp3_i  => joyp3_i,
      joyp4_i  => joyp4_i,
      joyp6_i  => joyp6_i,
      joyp9_i  => joyp9_i,
      joysel_o => joysel_o,
      joyp7_o  => joyp7_o,
      joy_l_o  => joy_l,
      joy_r_o  => joy_r,
      ext_l_o  => ext_l,
      ext_r_o  => ext_r
    );

  player1 <= map_pad(joy_l, ext_l, cfg2(3 downto 2), cfg2(5), seen9(0)) when joy_swap = '0' else
             map_pad(joy_r, ext_r, cfg2(3 downto 2), cfg2(5), seen9(1));
  player2 <= map_pad(joy_r, ext_r, cfg2(3 downto 2), cfg2(5), seen9(1)) when joy_swap = '0' else
             map_pad(joy_l, ext_l, cfg2(3 downto 2), cfg2(5), seen9(0));
  pot_lines <= joy2b_lines(player1, player2, osd_on);

  -- A plain joystick does not tell that it has a second button until the button is pressed.
  process (clk_sys)
  begin
    if rising_edge(clk_sys) then
      if rst_sys = '1' or atari_rst = '1' then
        seen9 <= "00";
      else
        seen9(0) <= seen9(0) or (ext_l(1) and not ext_l(3));
        seen9(1) <= seen9(1) or (ext_r(1) and not ext_r(3));
      end if;
    end if;
  end process;

  pad_start <= ext_l(2) or ext_r(2);

  ---------------------------------------------------------------------------------------------
  -- OSD controller
  ---------------------------------------------------------------------------------------------
  osd_i : entity work.osd_a8
    port map (
      clk_i        => clk_sys,
      rst_i        => rst_por,
      zx_keys_i    => zx_keys,
      joy_l_i      => joy_l,
      joy_r_i      => joy_r,
      btn_drive_i  => btn(0),
      btn_nmi_i    => btn(1),
      cold_req_i   => cold_req,
      pad_start_i  => pad_start,
      ps2_nav_i    => ps2_nav,
      osd_on_o     => osd_on,
      atari_rst_o  => atari_rst,
      joy_swap_o   => joy_swap,
      to_next_o    => to_next,
      scanlines_o  => scanlines,
      pause_o      => pause,
      warm_rst_o   => warm_rst,
      cfg0_o       => cfg0,
      cfg1_o       => cfg1,
      cfg2_o       => cfg2,
      speed_o      => speed,
      cart1_o      => cart1,
      cart2_o      => cart2,
      pal_rgb_o    => pal_rgb,
      pal_idx_o    => pal_idx,
      pal_col_o    => pal_col,
      scr_a_i      => scr_a,
      scr_d_o      => scr_d,
      scr2_a_i     => scr2_a,
      scr2_d_o     => scr2_d,
      sd_cs_n_o    => sd_cs0_n_o,
      sd_cs1_n_o   => sd_cs1_n_o,
      sd_sclk_o    => sd_sclk_o,
      sd_mosi_o    => sd_mosi_o,
      sd_miso_i    => sd_miso_i,
      mem_req_o    => mem_req,
      mem_we_o     => mem_we,
      mem_addr_o   => mem_addr,
      mem_wdata_o  => mem_wdata,
      mem_rdata_i  => mem_rdata,
      mem_ack_i    => mem_ack,
      uart_addr_o  => uart_addr,
      uart_en_o    => uart_en,
      uart_wr_o    => uart_wr,
      uart_wdata_o => uart_wdata,
      uart_rdata_i => uart_rdata,
      tape_data_o  => tape_data,
      tape_wr_o    => tape_wr,
      tape_reset_o => tape_reset,
      tape_empty_i => tape_empty,
      tape_full_i  => tape_full,
      tape_motor_i => tape_motor,
      sio_fast_o    => sio_fast,
      drive_wr_o    => drive_wr,
      drive_steps_o => drive_steps
    );

  ---------------------------------------------------------------------------------------------
  -- Atari
  ---------------------------------------------------------------------------------------------
  core_i : entity work.atari_next_core
    generic map (
      G_POKEYS => G_POKEYS,
      G_SID    => G_SID,
      G_PSG    => G_PSG
    )
    port map (
      clk_sys_i    => clk_sys,
      clk_mem_i    => clk_mem,
      clk_cap_i    => clk_cap,
      rst_i        => rst_por,
      atari_rst_i  => atari_rst,
      warm_rst_i   => warm_rst,
      pause_i      => pause,
      osd_on_i     => osd_on,
      cfg0_i       => cfg0,
      cfg1_i       => cfg1,
      cfg2_i       => cfg2,
      speed_i      => speed,
      cart1_i      => cart1,
      cart2_i      => cart2,
      pal_rgb_i    => pal_rgb,
      pal_idx_i    => pal_idx,
      pal_col_i    => pal_col,
      zx_keys_i    => zx_keys,
      joy1_i       => player1.joy,
      joy2_i       => player2.joy,
      pot_lines_i  => pot_lines,
      sio_fast_i   => sio_fast,
      ps2_clk_i    => ps2_clk_io,
      ps2_dat_i    => ps2_data_io,
      ps2_nav_o    => ps2_nav,
      hot_cold_o   => hot_cold,
      rgb_o        => rgb,
      hs_o         => vhs,
      vs_o         => vvs,
      blank_o      => vbl,
      audio_l_o    => snd_l,
      audio_r_o    => snd_r,
      o_req_i      => mem_req,
      o_we_i       => mem_we,
      o_addr_i     => mem_addr,
      o_wdata_i    => mem_wdata,
      o_rdata_o    => mem_rdata,
      o_ack_o      => mem_ack,
      uart_addr_i  => uart_addr,
      uart_en_i    => uart_en,
      uart_wr_i    => uart_wr,
      uart_wdata_i => uart_wdata,
      uart_rdata_o => uart_rdata,
      tape_data_i  => tape_data,
      tape_wr_i    => tape_wr,
      tape_reset_i => tape_reset,
      tape_empty_o => tape_empty,
      tape_full_o  => tape_full,
      tape_motor_o => tape_motor,
      ram_addr_o   => ram_addr_o,
      ram_data_io  => ram_data_io,
      ram_cs_n_o   => ram_cs_n_o,
      ram_oe_n_o   => ram_oe_n_o,
      ram_we_n_o   => ram_we_n_o,
      ram_lb_n_o   => ram_lb_n_o,
      ram_ub_n_o   => ram_ub_n_o
    );

  ---------------------------------------------------------------------------------------------
  -- Video
  ---------------------------------------------------------------------------------------------
  video_i : entity work.video_a8
    generic map (
      G_X0    => G_X0,
      G_OY_VS => G_OY_VS,
      G_VIC   => G_VIC
    )
    port map (
      clk_i       => clk_sys,
      clk_ser_i   => clk_ser,
      rst_i       => unlocked,
      rgb_i       => rgb,
      hs_i        => vhs,
      vs_i        => vvs,
      blank_i     => vbl,
      scanlines_i => scanlines,
      rgbs_i      => cfg2(4),
      osd_en_i    => osd_on,
      osd_a_o     => scr_a,
      osd_d_i     => scr_d,
      osd15_a_o   => scr2_a,
      osd15_d_i   => scr2_d,
      aud_l_i     => aud_l,
      aud_r_i     => aud_r,
      vga_rgb_o   => vga_rgb,
      vga_hs_n_o  => vga_hs_n,
      vga_vs_n_o  => vga_vs_n,
      de_o        => open,
      hx_o        => open,
      oy_o        => open,
      tmds_o      => open,
      hdmi_p_o    => hdmi_p_o,
      hdmi_n_o    => hdmi_n_o
    );

  vga_i : entity work.vga_out_issue5
    port map (
      clk_i     => clk_sys,
      clk_ph_i  => clk_ph,
      rst_i     => rst_sys,
      rgb_i     => vga_rgb,
      hsync_n_i => vga_hs_n,
      vsync_n_i => vga_vs_n,
      rgb_r_o   => rgb_r_o,
      rgb_g_o   => rgb_g_o,
      rgb_b_o   => rgb_b_o,
      hsync_o   => hsync_o,
      vsync_o   => vsync_o,
      vgaclk_o  => vgaclk_o,
      vgaclkn_o => vgaclkn_o
    );

  ---------------------------------------------------------------------------------------------
  -- Disk drive sound, then mute while the OSD menu has stopped the Atari (for HDMI, line out and speaker)
  ---------------------------------------------------------------------------------------------
  drive_rst <= rst_sys or atari_rst;
  drive_i : entity work.drive_sound
    port map (clk_i => clk_sys, rst_i => drive_rst, pause_i => pause, level_i => cfg2(7 downto 6),
              wr_i => drive_wr, steps_i => drive_steps,
              l_i => snd_l, r_i => snd_r, l_o => mix_l, r_o => mix_r);

  mute_i : entity work.audio_mute
    port map (clk_i => clk_sys, rst_i => rst_sys, mute_i => pause,
              l_i => mix_l, r_i => mix_r, l_o => aud_l, r_o => aud_r);

  ---------------------------------------------------------------------------------------------
  -- Analogue audio
  ---------------------------------------------------------------------------------------------
  process (clk_sys)
    variable sum : signed(16 downto 0);
  begin
    if rising_edge(clk_sys) then
      sum := resize(signed(aud_l), 17) + resize(signed(aud_r), 17);
      aud_mono <= std_logic_vector(sum(16 downto 1));
    end if;
  end process;

  dac_l_i : entity work.sigma_delta_dac
    port map (clk_i => clk_sys, rst_i => rst_sys, pcm_i => aud_l, dac_o => audioext_l_o);
  dac_r_i : entity work.sigma_delta_dac
    port map (clk_i => clk_sys, rst_i => rst_sys, pcm_i => aud_r, dac_o => audioext_r_o);
  dac_m_i : entity work.sigma_delta_dac
    port map (clk_i => clk_sys, rst_i => rst_sys, pcm_i => aud_mono, dac_o => audioint_o);

  ---------------------------------------------------------------------------------------------
  -- Unused parts of the board
  ---------------------------------------------------------------------------------------------
  ps2_clk_io     <= 'Z';                              -- keyboard, input only
  ps2_data_io    <= 'Z';
  ps2_pin6_io    <= 'Z';
  ps2_pin2_io    <= 'Z';

  flash_cs_n_o   <= '1';
  flash_sclk_o   <= '0';
  flash_mosi_o   <= '1';
  flash_wp_o     <= '0';
  flash_hold_o   <= '1';

  mic_port_o     <= '0';

  -- Expansion bus switched off, as in the official core with the bus disabled: address and
  -- control lines released, data buffer pointing to the FPGA (bus_y_o = 0).
  bus_rst_n_io   <= 'Z';
  bus_clk35_o    <= '1';
  bus_addr_o     <= (others => 'Z');
  bus_data_io    <= (others => 'Z');
  bus_int_n_o    <= 'Z';
  bus_ramcs_io   <= '0';
  bus_halt_n_o   <= '1';
  bus_iorq_n_o   <= 'Z';
  bus_m1_n_o     <= 'Z';
  bus_mreq_n_o   <= 'Z';
  bus_rd_n_io    <= 'Z';
  bus_wr_n_o     <= 'Z';
  bus_rfsh_n_o   <= '1';
  bus_busack_n_o <= '0';
  bus_y_o        <= '0';
  bus_p3_mtr_n_o <= '1';
  bus_p3_drd_n_o <= '1';
  bus_p3_dwr_n_o <= '1';

  i2c_scl_io     <= 'Z';
  i2c_sda_io     <= 'Z';

  esp_gpio0_io   <= 'Z';
  esp_gpio2_io   <= 'Z';
  esp_tx_o       <= '1';
  esp_cts_n_o    <= '1';

  accel_io       <= (others => 'Z');

  adc_control_o  <= 'Z';
  extras_o       <= 'Z';
  extras_2_io    <= 'Z';
  extras_3_io    <= 'Z';

end architecture rtl;
