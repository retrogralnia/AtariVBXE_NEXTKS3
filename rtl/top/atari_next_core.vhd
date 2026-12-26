-- The Atari XL/XE with VBXE, independent of the board: computer core, SRAM controller,
-- keyboards, serial bus and tape emulation, and the settings made by the OSD controller.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity atari_next_core is
  generic (
    G_POKEYS       : integer := 2;
    G_SID          : boolean := false;
    G_PSG          : boolean := false;
    G_SAMPLE       : boolean := false;
    G_PALETTE_PATH : string  := "rtl/vbxe/"
  );
  port (
    clk_sys_i    : in    std_logic;
    clk_mem_i    : in    std_logic;
    clk_cap_i    : in    std_logic;
    rst_i        : in    std_logic;
    -- control
    atari_rst_i  : in    std_logic;
    warm_rst_i   : in    std_logic;
    pause_i      : in    std_logic;
    osd_on_i     : in    std_logic;
    cfg0_i       : in    std_logic_vector(7 downto 0);
    cfg1_i       : in    std_logic_vector(7 downto 0);
    cfg2_i       : in    std_logic_vector(7 downto 0);
    speed_i      : in    std_logic_vector(5 downto 0);
    cart1_i      : in    std_logic_vector(7 downto 0);
    cart2_i      : in    std_logic_vector(7 downto 0);
    pal_rgb_i    : in    std_logic_vector(2 downto 0);
    pal_idx_i    : in    std_logic_vector(7 downto 0);
    pal_col_i    : in    std_logic_vector(6 downto 0);
    -- user input
    zx_keys_i    : in    t_zx_keys;
    joy1_i       : in    t_joy;
    joy2_i       : in    t_joy;
    fire2_i      : in    std_logic_vector(1 downto 0);   -- bit 0 = port 1
    fire3_i      : in    std_logic_vector(1 downto 0);
    ps2_clk_i    : in    std_logic;
    ps2_dat_i    : in    std_logic;
    ps2_nav_o    : out   std_logic_vector(15 downto 0);
    hot_cold_o   : out   std_logic;                      -- F10
    -- video and audio
    rgb_o        : out   t_rgb24;
    hs_o         : out   std_logic;
    vs_o         : out   std_logic;
    blank_o      : out   std_logic;
    audio_l_o    : out   std_logic_vector(15 downto 0);  -- two's complement
    audio_r_o    : out   std_logic_vector(15 downto 0);
    -- SRAM access of the OSD controller
    o_req_i      : in    std_logic;
    o_we_i       : in    std_logic;
    o_addr_i     : in    std_logic_vector(21 downto 0);
    o_wdata_i    : in    std_logic_vector(7 downto 0);
    o_rdata_o    : out   std_logic_vector(7 downto 0);
    o_ack_o      : out   std_logic;
    -- disk drive emulation (sio_handler)
    uart_addr_i  : in    std_logic_vector(4 downto 0);
    uart_en_i    : in    std_logic;
    uart_wr_i    : in    std_logic;
    uart_wdata_i : in    std_logic_vector(7 downto 0);
    uart_rdata_o : out   std_logic_vector(15 downto 0);
    -- tape
    tape_data_i  : in    std_logic_vector(31 downto 0);
    tape_wr_i    : in    std_logic;
    tape_reset_i : in    std_logic;
    tape_empty_o : out   std_logic;
    tape_full_o  : out   std_logic;
    tape_motor_o : out   std_logic;
    -- SRAM pins
    ram_addr_o   : out   std_logic_vector(20 downto 0);
    ram_data_io  : inout std_logic_vector(15 downto 0);
    ram_cs_n_o   : out   std_logic;
    ram_oe_n_o   : out   std_logic;
    ram_we_n_o   : out   std_logic;
    ram_lb_n_o   : out   std_logic;
    ram_ub_n_o   : out   std_logic
  );
end entity atari_next_core;

architecture rtl of atari_next_core is

  signal rst_n        : std_logic;
  signal atari_rst_n  : std_logic := '0';

  -- keys held down after a cold start
  constant C_HOLD_SHORT : natural := 25_000_000;     -- OPTION
  constant C_HOLD_LONG  : natural := 50_000_000;     -- START, SPACE
  signal hold_cnt     : natural range 0 to C_HOLD_LONG := 0;
  signal hold_option, hold_start, hold_space : std_logic := '0';

  -- keyboards
  signal zx_matrix    : std_logic_vector(63 downto 0);
  signal zx_shift, zx_ctrl, zx_break : std_logic;
  signal zx_start, zx_select, zx_option : std_logic;
  signal ps2_resp     : std_logic_vector(1 downto 0);
  signal ps2_start, ps2_select, ps2_option, ps2_freeze : std_logic;
  signal ps2_down     : std_logic_vector(511 downto 0);
  signal fkeys        : std_logic_vector(11 downto 0);
  alias  key_f9       : std_logic is fkeys(8);
  alias  key_f10      : std_logic is fkeys(9);
  signal kb_scan      : std_logic_vector(5 downto 0);
  signal kb_resp      : std_logic_vector(1 downto 0);
  signal con_start, con_select, con_option, freeze : std_logic;
  signal warm_reset   : std_logic;

  -- joysticks as the Atari sees them
  signal joy1_n, joy2_n : std_logic_vector(4 downto 0);
  signal pot0, pot1, pot2, pot3 : signed(7 downto 0);

  signal ram_select   : std_logic_vector(2 downto 0);
  signal vbxe_on      : std_logic;
  signal pm_config    : std_logic_vector(38 downto 0);

  -- serial bus
  signal sio_cmd, sio_txd, sio_rxd, sio_clock, sio_motor : std_logic;
  signal disk_rxd     : std_logic;
  signal en_179_early : std_logic;
  signal tape_active, tape_level, motor_on : std_logic;
  signal tape_audio   : std_logic_vector(7 downto 0);

  -- memory ports
  signal a_req, a_done, a_rd, a_wr, a_w8, a_w16, a_w32 : std_logic;
  signal a_addr       : std_logic_vector(24 downto 0);
  signal a_wdata, a_rdata : std_logic_vector(31 downto 0);
  signal v_addr       : std_logic_vector(18 downto 0);
  signal v_wdata, v_rdata : std_logic_vector(7 downto 0);
  signal v_we, v_req, v_ready : std_logic;

  function pot_level(pressed : std_logic) return signed is
  begin
    if pressed = '1' then
      return to_signed(127, 8);
    end if;
    return to_signed(-128, 8);
  end function;

begin

  ---------------------------------------------------------------------------------------------
  -- Reset and cold start keys
  ---------------------------------------------------------------------------------------------
  rst_n <= not rst_i;

  process (clk_sys_i)
  begin
    if rising_edge(clk_sys_i) then
      -- a register, because the Atari uses this as an asynchronous reset
      atari_rst_n <= not (rst_i or atari_rst_i);

      if atari_rst_n = '0' then
        hold_cnt <= 0;
      elsif hold_cnt /= C_HOLD_LONG then
        hold_cnt <= hold_cnt + 1;
      end if;

      hold_option <= '0';
      hold_start  <= '0';
      hold_space  <= '0';
      if hold_cnt < C_HOLD_SHORT then
        hold_option <= cfg1_i(5);
      end if;
      if hold_cnt /= C_HOLD_LONG then
        hold_start <= cfg1_i(6);
        hold_space <= cfg1_i(7);
      end if;
    end if;
  end process;

  hot_cold_o <= key_f10;
  warm_reset <= key_f9 or warm_rst_i;

  ---------------------------------------------------------------------------------------------
  -- Keyboards: membrane and PS/2 answer the scan of POKEY together
  ---------------------------------------------------------------------------------------------
  zx_map : entity work.keymap_zx2atari
    port map (
      zx_keys_i    => zx_keys_i,
      atari_keys_o => zx_matrix,
      shift_o      => zx_shift,
      ctrl_o       => zx_ctrl,
      break_o      => zx_break,
      start_o      => zx_start,
      select_o     => zx_select,
      option_o     => zx_option
    );

  ps2 : entity work.ps2_to_atari800
    generic map (
      ps2_enable    => 1,
      direct_enable => 0
    )
    port map (
      CLK               => clk_sys_i,
      RESET_N           => rst_n,
      PS2_CLK           => ps2_clk_i,
      PS2_DAT           => ps2_dat_i,
      INPUT             => (others => '0'),
      INPUT2            => (others => '0'),
      SPACE_FORCE       => '0',
      KEYBOARD_SCAN     => kb_scan,
      KEYBOARD_RESPONSE => ps2_resp,
      CONSOL_START      => ps2_start,
      CONSOL_SELECT     => ps2_select,
      CONSOL_OPTION     => ps2_option,
      FKEYS             => fkeys,
      FREEZER_ACTIVATE  => ps2_freeze,
      PS2_KEYS          => ps2_down,
      PS2_KEYS_NEXT_OUT => open
    );

  process (all)
    variable code : std_logic_vector(5 downto 0);
    variable user : std_logic_vector(1 downto 0);     -- active low
  begin
    code := not kb_scan;
    user := "11";
    if zx_matrix(to_integer(unsigned(code))) = '1' then
      user(0) := '0';
    end if;
    case kb_scan(5 downto 4) is
      when "00"   => user(1) := not zx_break;
      when "10"   => user(1) := not zx_shift;
      when "11"   => user(1) := not zx_ctrl;
      when others => null;
    end case;
    user := user and ps2_resp;

    -- the menu takes the keyboard away from the Atari
    if osd_on_i = '1' then
      user := "11";
    end if;
    -- cold start keys work in any case
    if hold_space = '1' and unsigned(code) = 33 then
      user(0) := '0';
    end if;
    kb_resp <= user;
  end process;

  con_start  <= hold_start  or ((zx_start  or ps2_start)  and not osd_on_i);
  con_option <= hold_option or ((zx_option or ps2_option) and not osd_on_i);
  con_select <= (zx_select or ps2_select) and not osd_on_i;
  freeze     <= ps2_freeze and not osd_on_i;

  -- keys for the menu
  ps2_nav_o <= (
    0  => ps2_down(16#175#),            -- up
    1  => ps2_down(16#172#),            -- down
    2  => ps2_down(16#16B#),            -- left
    3  => ps2_down(16#174#),            -- right
    4  => ps2_down(16#05A#),            -- enter
    5  => ps2_down(16#076#),            -- esc
    6  => ps2_down(16#029#),            -- space
    7  => ps2_down(16#007#),            -- F12
    8  => ps2_down(16#17D#),            -- page up
    9  => ps2_down(16#17A#),            -- page down
    10 => ps2_down(16#066#),            -- backspace
    11 => ps2_down(16#16C#),            -- home
    12 => ps2_down(16#169#),            -- end
    13 => ps2_down(16#078#),            -- F11
    others => '0');

  ---------------------------------------------------------------------------------------------
  -- Joysticks; second and third fire buttons drive the paddle inputs (Joy2B+)
  ---------------------------------------------------------------------------------------------
  joy1_n <= not joy1_i when osd_on_i = '0' else (others => '1');
  joy2_n <= not joy2_i when osd_on_i = '0' else (others => '1');
  pot0   <= pot_level(fire2_i(0) and not osd_on_i);
  pot1   <= pot_level(fire3_i(0) and not osd_on_i);
  pot2   <= pot_level(fire2_i(1) and not osd_on_i);
  pot3   <= pot_level(fire3_i(1) and not osd_on_i);

  ---------------------------------------------------------------------------------------------
  -- Configuration
  ---------------------------------------------------------------------------------------------
  ram_select <= "110" when cfg0_i(2 downto 0) = "111" else cfg0_i(2 downto 0);
  vbxe_on    <= cfg1_i(1) or cfg1_i(0);

  -- bits 38 down to 0, see INIT_CONFIG in pokeymax.vhdl
  pm_config <= "001" & "000"            -- mixer sources
             & "01" & '0'               -- PSG stereo mode, 16 step envelope
             & "00" & "00"              -- PSG volume profile, clock
             & "010" & "010"            -- SID filters
             & '0' & '0' & '0' & "01"   -- capabilities
             & '0' & '1' & '0'          -- IRQ of the extra POKEYs, saturation, channel mode
             & "10" & "11"              -- tape volume, GTIA sound on both channels
             & "1010" & "11"            -- mixer divider, channels on
             & '1' & cfg1_i(4);         -- mono detection, stereo

  ---------------------------------------------------------------------------------------------
  -- The computer
  ---------------------------------------------------------------------------------------------
  atari : entity work.atari800core_simple_sdram
    generic map (
      cycle_length      => 16,
      video_bits        => 8,
      palette           => 1,
      internal_rom      => 0,
      internal_ram      => 0,
      low_memory        => 0,
      external_vram     => 1,
      pokeymax_pokeys   => G_POKEYS,
      pokeymax_sid      => G_SID,
      pokeymax_psg      => G_PSG,
      pokeymax_sample   => G_SAMPLE,
      vbxe_palette_path => G_PALETTE_PATH
    )
    port map (
      CLK                         => clk_sys_i,
      RESET_N                     => atari_rst_n,
      POWER_RESET                 => key_f10,
      VIDEO_VS                    => vs_o,
      VIDEO_HS                    => hs_o,
      VIDEO_CS                    => open,
      VIDEO_B                     => rgb_o(7 downto 0),
      VIDEO_G                     => rgb_o(15 downto 8),
      VIDEO_R                     => rgb_o(23 downto 16),
      VIDEO_BLANK                 => blank_o,
      VIDEO_PIXCE                 => open,
      VIDEO_BURST                 => open,
      VIDEO_START_OF_FIELD        => open,
      VIDEO_ODD_LINE              => open,
      interlace_field             => open,
      interlace                   => open,
      interlace_enable            => '0',
      HBLANK                      => open,
      VBLANK                      => open,
      POKEYMAX_CONFIG             => pm_config,
      AUDIO_L                     => audio_l_o,
      AUDIO_R                     => audio_r_o,
      JOY1_n                      => joy1_n,
      JOY2_n                      => joy2_n,
      JOY3_n                      => "11111",
      JOY4_n                      => "11111",
      PADDLE0                     => pot0,
      PADDLE1                     => pot1,
      PADDLE2                     => pot2,
      PADDLE3                     => pot3,
      KEYBOARD_RESPONSE           => kb_resp,
      KEYBOARD_SCAN               => kb_scan,
      SIO_COMMAND                 => sio_cmd,
      SIO_RXD                     => sio_rxd,
      SIO_TXD                     => sio_txd,
      SIO_CLOCK                   => sio_clock,
      SIO_CLOCK_IN                => '1',
      SIO_PROC                    => '0',
      SIO_IRQ                     => '0',
      SIO_MOTOR                   => sio_motor,
      TAPE_AUDIO                  => tape_audio,
      ENABLE_179_EARLY            => en_179_early,
      PORTA_OUT_EXP               => open,
      CONSOL_OPTION               => con_option,
      CONSOL_SELECT               => con_select,
      CONSOL_START                => con_start,
      SDRAM_REQUEST               => a_req,
      SDRAM_REQUEST_COMPLETE      => a_done,
      SDRAM_READ_ENABLE           => a_rd,
      SDRAM_WRITE_ENABLE          => a_wr,
      SDRAM_ADDR                  => a_addr,
      SDRAM_DO                    => a_rdata,
      SDRAM_DI                    => a_wdata,
      SDRAM_32BIT_WRITE_ENABLE    => a_w32,
      SDRAM_16BIT_WRITE_ENABLE    => a_w16,
      SDRAM_8BIT_WRITE_ENABLE     => a_w8,
      SDRAM_REFRESH               => open,
      DMA_FETCH                   => '0',
      DMA_READ_ENABLE             => '0',
      DMA_32BIT_WRITE_ENABLE      => '0',
      DMA_16BIT_WRITE_ENABLE      => '0',
      DMA_8BIT_WRITE_ENABLE       => '0',
      DMA_ADDR                    => (others => '0'),
      DMA_WRITE_DATA              => (others => '0'),
      MEMORY_READY_DMA            => open,
      DMA_MEMORY_DATA             => open,
      RAM_SELECT                  => ram_select,
      PAL                         => '1',
      CLIP_SIDES                  => cfg2_i(1),
      GTIA_XCOLOR                 => cfg2_i(0),
      RESET_RNMI                  => warm_reset,
      ATARI800MODE                => cfg0_i(3),
      ATARI800MODE_16K            => cfg0_i(4),
      PBI_ROM_MODE                => cfg0_i(5),
      XEX_LOADER_MODE             => cfg0_i(6),
      RTC                         => (others => '0'),
      CLK_CONF                    => "100",
      VBXE_SWITCH                 => vbxe_on,
      VBXE_REG_BASE               => cfg1_i(1),
      VBXE_VER_127                => cfg1_i(2),
      VBXE_TURBO                  => cfg1_i(3),
      VBXE_PALETTE_RGB            => pal_rgb_i,
      VBXE_PALETTE_INDEX          => pal_idx_i,
      VBXE_PALETTE_COLOR          => pal_col_i,
      HALT                        => pause_i,
      THROTTLE_COUNT_6502         => speed_i,
      emulated_cartridge_select   => cart1_i,
      emulated_cartridge2_select  => cart2_i,
      EMU_FLASH_REQUEST           => open,
      EMU_FLASH_SLAVE             => open,
      freezer_enable              => cfg0_i(7),
      freezer_activate            => freeze,
      VRAM_ADDR                   => v_addr,
      VRAM_WDATA                  => v_wdata,
      VRAM_WE                     => v_we,
      VRAM_REQ                    => v_req,
      VRAM_READY                  => v_ready,
      VRAM_RDATA                  => v_rdata
    );

  ---------------------------------------------------------------------------------------------
  -- Serial bus: disk drives (sio_handler) and cassette recorder
  ---------------------------------------------------------------------------------------------
  drives : entity work.sio_handler
    port map (
      CLK          => clk_sys_i,
      ADDR         => uart_addr_i,
      CPU_DATA_IN  => uart_wdata_i,
      EN           => uart_en_i,
      WR_EN        => uart_wr_i,
      RESET_N      => rst_n,
      POKEY_ENABLE => en_179_early,
      SIO_DATA_IN  => disk_rxd,
      SIO_COMMAND  => sio_cmd,
      SIO_DATA_OUT => sio_txd,
      SIO_CLK_OUT  => sio_clock,
      DATA_OUT     => uart_rdata_o
    );

  motor_on <= not sio_motor;

  tape : entity work.tape_handler
    generic map (wave_sound => 1)
    port map (
      clk           => clk_sys_i,
      reset_n       => rst_n,
      data_in       => tape_data_i,
      wr_en         => tape_wr_i,
      fifo_reset    => tape_reset_i,
      fifo_empty    => tape_empty_o,
      fifo_full     => tape_full_o,
      fsk_active    => tape_active,
      pwm_active    => open,
      fsk_out       => tape_level,
      pwm_out       => open,
      pwm_invert    => '0',
      fsk_motor     => motor_on,
      pwm_motor     => '0',
      tape_sound_en => '1',
      audio_out     => tape_audio
    );

  tape_motor_o <= motor_on;
  sio_rxd      <= tape_level when tape_active = '1' and motor_on = '1' else disk_rxd;

  ---------------------------------------------------------------------------------------------
  -- Memory
  ---------------------------------------------------------------------------------------------
  mem : entity work.sram_tdm
    port map (
      clk_sys     => clk_sys_i,
      clk_mem     => clk_mem_i,
      clk_cap     => clk_cap_i,
      rst         => rst_i,
      v_addr      => v_addr,
      v_wdata     => v_wdata,
      v_we        => v_we,
      v_req       => v_req,
      v_ready     => v_ready,
      v_rdata     => v_rdata,
      a_req       => a_req,
      a_rd        => a_rd,
      a_wr        => a_wr,
      a_addr      => a_addr,
      a_wdata     => a_wdata,
      a_w8        => a_w8,
      a_w16       => a_w16,
      a_w32       => a_w32,
      a_rdata     => a_rdata,
      a_complete  => a_done,
      o_req       => o_req_i,
      o_we        => o_we_i,
      o_addr      => o_addr_i,
      o_wdata     => o_wdata_i,
      o_rdata     => o_rdata_o,
      o_ack       => o_ack_o,
      ram_addr_o  => ram_addr_o,
      ram_data_io => ram_data_io,
      ram_cs_n_o  => ram_cs_n_o,
      ram_oe_n_o  => ram_oe_n_o,
      ram_we_n_o  => ram_we_n_o,
      ram_lb_n_o  => ram_lb_n_o,
      ram_ub_n_o  => ram_ub_n_o
    );

end architecture rtl;
