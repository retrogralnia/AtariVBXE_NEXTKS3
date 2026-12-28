-- System controller: a 6502 with its own memory that runs the OSD, loads files from the SD
-- card, serves the emulated disk drives and the tape, and configures the Atari.
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- One CPU cycle takes four clk_i periods ("phase" 0..3):
--   0  the CPU address is stable; block RAMs start to read; sio_handler gets its enable next
--   1  writes take effect; sio_handler loads its result register
--   2  the read data of the addressed block is stored in cpu_di
--   3  the CPU takes cpu_di and moves on; auto-increment after a boot ROM read
--
-- Memory: 0000-0FFF RAM, 1000-11FF OSD screen, 2000-5FFF RAM, 8000-FFFF ROM except
-- D000-D0FF I/O. Everything else reads FF.
--
-- I/O (D0xx, fully decoded, so dummy reads elsewhere have no effect):
--   00-07 R   membrane rows              08/09 R   joystick left/right
--   0A R      buttons                    0B/0C R   PS/2 navigation keys
--   10 RW     control: 0 OSD on, 1 Atari reset, 2 joystick swap, 3 to ZX Next, 4 scanlines,
--             5 pause, 6 warm reset, 7 storage only
--   11/13/17 RW  configuration 0/1/2     12 R      50 Hz frame counter
--   14 RW     CPU speed                  15/16 RW  cartridge type 1/2
--   18        W start SPI byte, R last byte received
--   19 RW     0 CS active, 1 fast, 2 second card; R bit 7 busy
--   1A        W clear SPI CRC, R CRC low; 1B R CRC high
--   20-22 W   SRAM address               23        W write byte, R last byte read
--   24 W      read SRAM byte             25 R      bit 7 SRAM busy
--   28/29 W   boot ROM address           2B R      boot ROM byte, address + 1
--   2C/2D W   palette index/colour       2E W      write palette, bits 2:0 = B G R
--   30-33 W   tape word, 33 sends it     34        W bit 0 tape reset; R 0 empty, 1 full, 2 motor
--   35 W      drive sound: bits 6:0 head steps 0..40, bit 7 back to track 0
--   40-5F RW  sio_handler                60 R      high byte of the last sio_handler read

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;
use work.osd_rom_pkg.all;
use work.boot_rom_pkg.all;

entity osd_a8 is
  port (
    clk_i        : in  std_logic;
    rst_i        : in  std_logic;
    -- user input
    zx_keys_i    : in  t_zx_keys;
    joy_l_i      : in  t_joy;
    joy_r_i      : in  t_joy;
    btn_drive_i  : in  std_logic;
    btn_nmi_i    : in  std_logic;
    cold_req_i   : in  std_logic;
    pad_start_i  : in  std_logic;
    ps2_nav_i    : in  std_logic_vector(15 downto 0);
    -- control and configuration
    osd_on_o     : out std_logic;
    atari_rst_o  : out std_logic;
    joy_swap_o   : out std_logic;
    to_next_o    : out std_logic;
    scanlines_o  : out std_logic;
    pause_o      : out std_logic;
    warm_rst_o   : out std_logic;
    cfg0_o       : out std_logic_vector(7 downto 0);
    cfg1_o       : out std_logic_vector(7 downto 0);
    cfg2_o       : out std_logic_vector(7 downto 0);
    speed_o      : out std_logic_vector(5 downto 0);
    cart1_o      : out std_logic_vector(7 downto 0);
    cart2_o      : out std_logic_vector(7 downto 0);
    pal_rgb_o    : out std_logic_vector(2 downto 0);
    pal_idx_o    : out std_logic_vector(7 downto 0);
    pal_col_o    : out std_logic_vector(6 downto 0);
    -- OSD screen, two asynchronous read ports
    scr_a_i      : in  std_logic_vector(8 downto 0);
    scr_d_o      : out std_logic_vector(7 downto 0);
    scr2_a_i     : in  std_logic_vector(8 downto 0);
    scr2_d_o     : out std_logic_vector(7 downto 0);
    -- SD cards
    sd_cs_n_o    : out std_logic;
    sd_cs1_n_o   : out std_logic;
    sd_sclk_o    : out std_logic;
    sd_mosi_o    : out std_logic;
    sd_miso_i    : in  std_logic;
    -- SRAM
    mem_req_o    : out std_logic;
    mem_we_o     : out std_logic;
    mem_addr_o   : out std_logic_vector(21 downto 0);
    mem_wdata_o  : out std_logic_vector(7 downto 0);
    mem_rdata_i  : in  std_logic_vector(7 downto 0);
    mem_ack_i    : in  std_logic;
    -- sio_handler
    uart_addr_o  : out std_logic_vector(4 downto 0);
    uart_en_o    : out std_logic;
    uart_wr_o    : out std_logic;
    uart_wdata_o : out std_logic_vector(7 downto 0);
    uart_rdata_i : in  std_logic_vector(15 downto 0);
    -- tape_handler
    tape_data_o  : out std_logic_vector(31 downto 0);
    tape_wr_o    : out std_logic;
    tape_reset_o : out std_logic;
    tape_empty_i : in  std_logic;
    tape_full_i  : in  std_logic;
    tape_motor_i : in  std_logic;
    -- drive_sound
    sio_fast_o    : out std_logic_vector(7 downto 0) := (others => '0');
    drive_wr_o    : out std_logic := '0';
    drive_steps_o : out std_logic_vector(7 downto 0) := (others => '0')
  );
end entity osd_a8;

architecture rtl of osd_a8 is

  subtype t_byte is std_logic_vector(7 downto 0);
  type t_bytes is array (natural range <>) of t_byte;

  attribute ram_style : string;
  attribute rom_style : string;

  -- CPU
  signal phase   : unsigned(1 downto 0) := "00";
  signal cpu_en  : std_logic;
  signal cpu_a_u : unsigned(15 downto 0);
  signal cpu_do_u: unsigned(7 downto 0);
  signal cpu_a   : std_logic_vector(15 downto 0);
  signal cpu_do  : t_byte;
  signal cpu_we  : std_logic;
  signal cpu_di  : t_byte := x"FF";

  -- address decoder
  type t_region is (IN_NONE, IN_LOW, IN_SCREEN, IN_MID, IN_HIGH, IN_ROM, IN_IO);
  signal region  : t_region;
  signal wr_now  : std_logic;                       -- phase 1 of a write cycle
  signal io_wr   : std_logic;                       -- the same for the I/O page
  signal io_rd   : std_logic;                       -- read cycle in the I/O page
  signal reg     : natural range 0 to 255;          -- I/O register number
  signal is_uart : std_logic;

  -- memories
  signal ram_low  : t_bytes(0 to 4095) := (others => x"00");
  signal ram_mid  : t_bytes(0 to 8191) := (others => x"00");
  signal ram_high : t_bytes(0 to 8191) := (others => x"00");
  attribute ram_style of ram_low  : signal is "block";
  attribute ram_style of ram_mid  : signal is "block";
  attribute ram_style of ram_high : signal is "block";
  signal scr_mem  : t_bytes(0 to 511) := (others => x"20");
  attribute ram_style of scr_mem  : signal is "distributed";
  signal fw_rom   : t_osd_rom := OSD_ROM;
  signal bt_rom   : t_boot_rom := BOOT_ROM;
  attribute rom_style of fw_rom : signal is "block";
  attribute rom_style of bt_rom : signal is "block";
  signal ram_low_q, ram_mid_q, ram_high_q, rom_q, boot_q, scr_q : t_byte := x"FF";
  signal boot_ptr : unsigned(15 downto 0) := (others => '0');

  -- registers
  signal ctrl, cfg0, cfg1, cfg2, cart1, cart2 : t_byte := x"00";
  signal speed    : std_logic_vector(5 downto 0) := (others => '0');
  signal frames   : unsigned(7 downto 0) := (others => '0');
  constant C_FRAME_CLKS : positive := C_CLK_SYS_HZ / 50;
  signal frame_div : natural range 0 to C_FRAME_CLKS - 1 := 0;
  signal pal_rgb  : std_logic_vector(2 downto 0) := "000";
  signal pal_idx  : t_byte := x"00";
  signal pal_col  : std_logic_vector(6 downto 0) := (others => '0');
  signal tape_word : std_logic_vector(31 downto 0) := (others => '0');
  signal tape_wr  : std_logic := '0';
  signal tape_rst : std_logic := '1';

  -- SPI
  signal sd_ctl   : std_logic_vector(2 downto 0) := "000";
  signal spi_start, spi_busy, crc_clr : std_logic := '0';
  signal spi_rx   : t_byte;
  signal spi_crc  : std_logic_vector(15 downto 0);

  -- SRAM port. mem_ptr is the address for the next access; mem_adr belongs to the running one,
  -- so a new address may already be written while an access is still waiting.
  signal mem_ptr  : unsigned(21 downto 0) := (others => '0');
  signal mem_adr  : std_logic_vector(21 downto 0) := (others => '0');
  signal mem_req, mem_we : std_logic := '0';
  signal mem_wd, mem_rd  : t_byte := x"00";

  -- sio_handler
  signal uart_en, uart_wr : std_logic := '0';
  signal uart_hi  : t_byte := x"00";

  signal io_q     : t_byte;

begin

  ---------------------------------------------------------------------------------------------
  -- CPU
  ---------------------------------------------------------------------------------------------
  cpu : entity work.cpu_65xx
    generic map (
      pipelineOpcode => false,
      pipelineAluMux => false,
      pipelineAluOut => false
    )
    port map (
      clk         => clk_i,
      enable      => cpu_en,
      halt        => '0',
      reset       => rst_i,
      nmi_n       => '1',
      irq_n       => '1',
      so_n        => '1',
      d           => unsigned(cpu_di),
      q           => cpu_do_u,
      addr        => cpu_a_u,
      we          => cpu_we,
      debugOpcode => open,
      debugJam    => open,
      debugPc     => open,
      debugA      => open,
      debugX      => open,
      debugY      => open,
      debugS      => open,
      debug_flags => open
    );

  -- the CPU core needs its enable to take over the reset state
  cpu_en <= '1' when phase = 3 or rst_i = '1' else '0';
  cpu_a  <= std_logic_vector(cpu_a_u);
  cpu_do <= std_logic_vector(cpu_do_u);

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      if rst_i = '1' then
        phase <= "00";
      else
        phase <= phase + 1;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------------------------------------
  -- Address decoder
  ---------------------------------------------------------------------------------------------
  process (all)
  begin
    region <= IN_NONE;
    if cpu_a(15) = '1' then
      if cpu_a(14 downto 8) = "1010000" then
        region <= IN_IO;
      else
        region <= IN_ROM;
      end if;
    else
      case cpu_a(14 downto 12) is
        when "000"         => region <= IN_LOW;
        when "001"         =>
          if cpu_a(11 downto 9) = "000" then
            region <= IN_SCREEN;
          end if;
        when "010" | "011" => region <= IN_MID;
        when "100" | "101" => region <= IN_HIGH;
        when others        => null;
      end case;
    end if;
  end process;

  reg     <= to_integer(unsigned(cpu_a(7 downto 0)));
  wr_now  <= '1' when cpu_we = '1' and phase = 1 and rst_i = '0' else '0';
  io_wr   <= '1' when wr_now = '1' and region = IN_IO else '0';
  io_rd   <= '1' when cpu_we = '0' and region = IN_IO and rst_i = '0' else '0';
  is_uart <= '1' when cpu_a(7 downto 5) = "010" else '0';

  ---------------------------------------------------------------------------------------------
  -- Memories
  ---------------------------------------------------------------------------------------------
  process (clk_i)
    variable a : natural range 0 to 4095;
  begin
    if rising_edge(clk_i) then
      a := to_integer(unsigned(cpu_a(11 downto 0)));
      if wr_now = '1' and region = IN_LOW then
        ram_low(a) <= cpu_do;
      end if;
      ram_low_q <= ram_low(a);
    end if;
  end process;

  process (clk_i)
    variable a : natural range 0 to 8191;
  begin
    if rising_edge(clk_i) then
      a := to_integer(unsigned(cpu_a(12 downto 0)));
      if wr_now = '1' and region = IN_MID then
        ram_mid(a) <= cpu_do;
      end if;
      ram_mid_q <= ram_mid(a);
    end if;
  end process;

  process (clk_i)
    variable a : natural range 0 to 8191;
  begin
    if rising_edge(clk_i) then
      a := to_integer(unsigned(cpu_a(12 downto 0)));
      if wr_now = '1' and region = IN_HIGH then
        ram_high(a) <= cpu_do;
      end if;
      ram_high_q <= ram_high(a);
    end if;
  end process;

  -- OSD screen: LUT RAM with one write/read port for the CPU and two read ports for the video
  process (clk_i)
  begin
    if rising_edge(clk_i) then
      if wr_now = '1' and region = IN_SCREEN then
        scr_mem(to_integer(unsigned(cpu_a(8 downto 0)))) <= cpu_do;
      end if;
    end if;
  end process;
  scr_q    <= scr_mem(to_integer(unsigned(cpu_a(8 downto 0))));
  scr_d_o  <= scr_mem(to_integer(unsigned(scr_a_i)));
  scr2_d_o <= scr_mem(to_integer(unsigned(scr2_a_i)));

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      rom_q <= fw_rom(to_integer(unsigned(cpu_a(14 downto 0))));
      if boot_ptr <= t_boot_rom'high then
        boot_q <= bt_rom(to_integer(boot_ptr));
      end if;
    end if;
  end process;

  ---------------------------------------------------------------------------------------------
  -- Read data
  ---------------------------------------------------------------------------------------------
  process (all)
  begin
    io_q <= x"FF";
    if is_uart = '1' then
      io_q <= uart_rdata_i(7 downto 0);
    else
      case reg is
        when 16#00# to 16#07# =>
          io_q(7) <= '0';
          for c in 0 to 6 loop
            io_q(c) <= zx_keys_i((reg mod 8) * 7 + c);
          end loop;
        when 16#08# => io_q <= "000" & joy_l_i;
        when 16#09# => io_q <= "000" & joy_r_i;
        when 16#0A# => io_q <= "0000" & pad_start_i & cold_req_i & btn_nmi_i & btn_drive_i;
        when 16#0B# => io_q <= ps2_nav_i(7 downto 0);
        when 16#0C# => io_q <= ps2_nav_i(15 downto 8);
        when 16#10# => io_q <= ctrl;
        when 16#11# => io_q <= cfg0;
        when 16#12# => io_q <= std_logic_vector(frames);
        when 16#13# => io_q <= cfg1;
        when 16#14# => io_q <= "00" & speed;
        when 16#15# => io_q <= cart1;
        when 16#16# => io_q <= cart2;
        when 16#17# => io_q <= cfg2;
        when 16#18# => io_q <= spi_rx;
        when 16#19# => io_q <= spi_busy & "0000" & sd_ctl;
        when 16#1A# => io_q <= spi_crc(7 downto 0);
        when 16#1B# => io_q <= spi_crc(15 downto 8);
        when 16#23# => io_q <= mem_rd;
        when 16#25# => io_q <= mem_req & "0000000";
        when 16#2B# =>
          if boot_ptr <= t_boot_rom'high then
            io_q <= boot_q;
          end if;
        when 16#34# => io_q <= "00000" & tape_motor_i & tape_full_i & tape_empty_i;
        when 16#60# => io_q <= uart_hi;
        when others => null;
      end case;
    end if;
  end process;

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      if phase = 2 then
        case region is
          when IN_LOW    => cpu_di <= ram_low_q;
          when IN_MID    => cpu_di <= ram_mid_q;
          when IN_HIGH   => cpu_di <= ram_high_q;
          when IN_SCREEN => cpu_di <= scr_q;
          when IN_ROM    => cpu_di <= rom_q;
          when IN_IO     => cpu_di <= io_q;
          when IN_NONE   => cpu_di <= x"FF";
        end case;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------------------------------------
  -- Registers
  ---------------------------------------------------------------------------------------------
  process (clk_i)
  begin
    if rising_edge(clk_i) then
      -- one-clock pulses
      spi_start <= '0';
      crc_clr   <= '0';
      tape_wr   <= '0';
      drive_wr_o <= '0';
      uart_wr   <= '0';
      uart_en   <= '0';

      if phase = 1 then
        pal_rgb <= "000";
      end if;

      if frame_div = C_FRAME_CLKS - 1 then
        frame_div <= 0;
        frames    <= frames + 1;
      else
        frame_div <= frame_div + 1;
      end if;

      -- SRAM handshake
      if mem_req = '1' and mem_ack_i = '1' then
        mem_req <= '0';
        if mem_we = '0' then
          mem_rd <= mem_rdata_i;
        end if;
      end if;

      -- read side effects
      if io_rd = '1' and is_uart = '1' then
        if phase = 0 then
          uart_en <= '1';
        elsif phase = 2 then
          uart_hi <= uart_rdata_i(15 downto 8);
        end if;
      end if;
      if io_rd = '1' and reg = 16#2B# and phase = 3 then
        boot_ptr <= boot_ptr + 1;
      end if;

      if io_wr = '1' then
        if is_uart = '1' then
          uart_wr <= '1';
        end if;
        case reg is
          when 16#10# => ctrl  <= cpu_do;
          when 16#11# => cfg0  <= cpu_do;
          when 16#13# => cfg1  <= cpu_do;
          when 16#14# => speed <= cpu_do(5 downto 0);
          when 16#15# => cart1 <= cpu_do;
          when 16#16# => cart2 <= cpu_do;
          when 16#17# => cfg2  <= cpu_do;
          when 16#18# => spi_start <= '1';
          when 16#19# => sd_ctl <= cpu_do(2 downto 0);
          when 16#1A# => crc_clr <= '1';
          when 16#20# => mem_ptr(7 downto 0)   <= unsigned(cpu_do);
          when 16#21# => mem_ptr(15 downto 8)  <= unsigned(cpu_do);
          when 16#22# => mem_ptr(21 downto 16) <= unsigned(cpu_do(5 downto 0));
          when 16#23# | 16#24# =>
            if mem_req = '0' then           -- a start during an access is ignored
              mem_req <= '1';
              mem_adr <= std_logic_vector(mem_ptr);
              mem_ptr <= mem_ptr + 1;
              if reg = 16#23# then
                mem_we <= '1';
                mem_wd <= cpu_do;
              else
                mem_we <= '0';
              end if;
            end if;
          when 16#28# => boot_ptr(7 downto 0)  <= unsigned(cpu_do);
          when 16#29# => boot_ptr(15 downto 8) <= unsigned(cpu_do);
          when 16#2C# => pal_idx <= cpu_do;
          when 16#2D# => pal_col <= cpu_do(6 downto 0);
          when 16#2E# => pal_rgb <= cpu_do(2 downto 0);
          when 16#30# => tape_word(7 downto 0)   <= cpu_do;
          when 16#31# => tape_word(15 downto 8)  <= cpu_do;
          when 16#32# => tape_word(23 downto 16) <= cpu_do;
          when 16#33# => tape_word(31 downto 24) <= cpu_do;
                         tape_wr <= '1';
          when 16#34# => tape_rst <= cpu_do(0);
          when 16#36# => sio_fast_o <= cpu_do;
          when 16#35# => drive_steps_o <= cpu_do;
                         drive_wr_o <= '1';
          when others => null;
        end case;
      end if;

      if rst_i = '1' then
        ctrl      <= x"02";
        cfg0      <= x"01";
        cfg1      <= x"11";
        cfg2      <= x"00";
        speed     <= "000001";
        cart1     <= x"00";
        cart2     <= x"00";
        sd_ctl    <= "000";
        mem_req   <= '0';
        mem_we    <= '0';
        pal_rgb   <= "000";
        tape_rst  <= '1';
        frames    <= (others => '0');
        frame_div <= 0;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------------------------------------
  -- SPI
  ---------------------------------------------------------------------------------------------
  -- cpu_do is stable until the end of phase 3; spi_start is active in phase 2.
  spi : entity work.spi_master
    port map (
      clk_i     => clk_i,
      rst_i     => rst_i,
      fast_i    => sd_ctl(1),
      start_i   => spi_start,
      tx_i      => cpu_do,
      rx_o      => spi_rx,
      busy_o    => spi_busy,
      sclk_o    => sd_sclk_o,
      mosi_o    => sd_mosi_o,
      miso_i    => sd_miso_i,
      crc_clr_i => crc_clr,
      crc_o     => spi_crc
    );

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      sd_cs_n_o  <= rst_i or not (sd_ctl(0) and not sd_ctl(2));
      sd_cs1_n_o <= rst_i or not (sd_ctl(0) and sd_ctl(2));
    end if;
  end process;

  ---------------------------------------------------------------------------------------------
  -- Outputs
  ---------------------------------------------------------------------------------------------
  osd_on_o     <= ctrl(0);
  atari_rst_o  <= ctrl(1);
  joy_swap_o   <= ctrl(2);
  to_next_o    <= ctrl(3);
  scanlines_o  <= ctrl(4);
  pause_o      <= ctrl(5);
  warm_rst_o   <= ctrl(6);
  cfg0_o       <= cfg0;
  cfg1_o       <= cfg1;
  cfg2_o       <= cfg2;
  speed_o      <= speed;
  cart1_o      <= cart1;
  cart2_o      <= cart2;
  pal_rgb_o    <= pal_rgb;
  pal_idx_o    <= pal_idx;
  pal_col_o    <= pal_col;

  mem_req_o    <= mem_req;
  mem_we_o     <= mem_we;
  mem_addr_o   <= mem_adr;
  mem_wdata_o  <= mem_wd;

  uart_addr_o  <= cpu_a(4 downto 0);
  uart_en_o    <= uart_en;
  uart_wr_o    <= uart_wr;              -- active in phase 2, address and data still stable
  uart_wdata_o <= cpu_do;

  tape_data_o  <= tape_word;
  tape_wr_o    <= tape_wr;
  tape_reset_o <= tape_rst;

end architecture rtl;
