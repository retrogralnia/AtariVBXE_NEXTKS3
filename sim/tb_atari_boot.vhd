-- ============================================================================
-- tb_atari_boot: whole Issue 5 top with SRAM and SD card models.
--   * OSD firmware copies AltirraOS/BASIC from the boot ROM to SRAM and releases the Atari
--   * reports the Atari video window (first/last non-blank pixel relative to HSYNC,
--     first/last non-blank line relative to VSYNC) -> G_X0 / G_OY_VS
--   * writes every G_DUMP_EVERY-th output frame (720x576, after the scandoubler) as PPM
-- run from the project root (palette .mem paths are relative)
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity tb_atari_boot is
  generic (
    G_FRAMES     : natural := 12;
    G_DUMP_EVERY : natural := 3;
    G_SD_IMG     : string  := "build/sim/sd.img";
    G_OUT        : string  := "build/sim/frame";
    -- fast mode: ROMs preloaded into the SRAM model (build/sim/rom_110000.bin), the Atari
    -- starts while the OSD still copies the same bytes, CPU at 16x until the first picture
    G_FAST       : boolean := false
  );
end entity;

architecture sim of tb_atari_boot is
  signal clk50 : std_logic := '0';
  signal ram_addr : std_logic_vector(20 downto 0);
  signal ram_dq   : std_logic_vector(15 downto 0);
  signal ram_cs_n, ram_oe_n, ram_we_n, ram_lb_n, ram_ub_n : std_logic;
  signal sd_cs0_n, sd_cs1_n, sd_sclk, sd_mosi, sd_miso : std_logic;
  signal keyb_row : std_logic_vector(7 downto 0);
  signal sram_err : natural;
  signal hdmi_p, hdmi_n : std_logic_vector(3 downto 0);
  signal done : boolean := false;

  type cfile is file of character;
  function sel(c : boolean; a, b : string) return string is
  begin
    if c then return a; else return b; end if;
  end function;
  signal picture : boolean := false;
begin
  clk50 <= not clk50 after 10 ns when not done;

  dut : entity work.atari_next_top_issue5
    generic map (G_POR_BITS => 10)
    port map (
      clock_50_i => clk50,
      ram_addr_o => ram_addr, ram_data_io => ram_dq,
      ram_lb_n_o => ram_lb_n, ram_ub_n_o => ram_ub_n, ram_oe_n_o => ram_oe_n,
      ram_we_n_o => ram_we_n, ram_cs_n_o => ram_cs_n,
      sd_cs0_n_o => sd_cs0_n, sd_cs1_n_o => sd_cs1_n, sd_sclk_o => sd_sclk,
      sd_mosi_o => sd_mosi, sd_miso_i => sd_miso,
      flash_miso_i => '1',
      joyp1_i => '1', joyp2_i => '1', joyp3_i => '1', joyp4_i => '1', joyp6_i => '1', joyp9_i => '1',
      ear_port_i => '0',
      btn_divmmc_n_i => '1', btn_multiface_n_i => '1', btn_reset_n_i => '1',
      keyb_row_o => keyb_row, keyb_col_i => (others => '1'),
      bus_int_in_i => '1', bus_nmi_n_i => '1', bus_romcs_i => '0', bus_wait_n_i => '1',
      bus_busreq_n_i => '1', bus_iorqula_n_i => '1',
      hdmi_p_o => hdmi_p, hdmi_n_o => hdmi_n,
      esp_rx_i => '1', esp_rtr_n_i => '1',
      XADC_VP => '0', XADC_VN => '0', XADC_15P => '0', XADC_15N => '0', XADC_7P => '0', XADC_7N => '0'
    );

  sram : entity work.is61wv204816_model
    generic map (G_INIT => sel(G_FAST, "build/sim/rom_110000.bin", ""), G_INIT_ADDR => 16#110000#)
    port map (addr => ram_addr, dq => ram_dq, cs_n => ram_cs_n, oe_n => ram_oe_n, we_n => ram_we_n,
              lb_n => ram_lb_n, ub_n => ram_ub_n, errors => sram_err);

  sd : entity work.sd_card_model
    generic map (G_IMG => G_SD_IMG)
    port map (cs_n_i => sd_cs0_n, sclk_i => sd_sclk, mosi_i => sd_mosi, miso_o => sd_miso, reads_o => open);

  -- ---- Atari side: video window -------------------------------------------------------
  atari_win : process
    alias clk   is << signal .tb_atari_boot.dut.clk_sys : std_logic >>;
    alias hs    is << signal .tb_atari_boot.dut.vhs : std_logic >>;
    alias vs    is << signal .tb_atari_boot.dut.vvs : std_logic >>;
    alias bl    is << signal .tb_atari_boot.dut.vbl : std_logic >>;
    alias rgb   is << signal .tb_atari_boot.dut.rgb : t_rgb24 >>;
    variable hpos, line, fx0, fx1, fy0, fy1, frames, nb : integer := 0;
    variable hs_q, vs_q : std_logic := '0';
  begin
    wait until rising_edge(clk);
    if hs = '1' and hs_q = '0' then
      hpos := 0; line := line + 1;
    else
      hpos := hpos + 1;
    end if;
    if vs = '1' and vs_q = '0' then
      if frames > 0 then
        report "ATARI frame " & integer'image(frames) & ": lines " & integer'image(line) &
               ", non-blank x " & integer'image(fx0) & ".." & integer'image(fx1) &
               " y " & integer'image(fy0) & ".." & integer'image(fy1) &
               " (" & integer'image(nb) & " non-black pixels)";
      end if;
      frames := frames + 1; line := 0;
      fx0 := 99999; fx1 := -1; fy0 := 99999; fy1 := -1; nb := 0;
    end if;
    if bl = '0' then
      if hpos < fx0 then fx0 := hpos; end if;
      if hpos > fx1 then fx1 := hpos; end if;
      if line < fy0 then fy0 := line; end if;
      if line > fy1 then fy1 := line; end if;
      if rgb /= x"000000" then nb := nb + 1; end if;
    end if;
    hs_q := hs; vs_q := vs;
  end process;

  -- ---- Atari CPU: 8 address samples per frame (is the OS running?) ----------------------
  cpu_mon : process
    alias clk  is << signal .tb_atari_boot.dut.clk_sys : std_logic >>;
    alias vs   is << signal .tb_atari_boot.dut.vvs : std_logic >>;
    alias addr is << signal .tb_atari_boot.dut.core_i.atari.atari800xl.CPU_ADDR : std_logic_vector(15 downto 0) >>;
    variable n : natural := 0;
    variable vs_q : std_logic := '0';
    variable l : string(1 to 40) := (others => ' ');
    function hx(v : std_logic_vector(15 downto 0)) return string is
      constant H : string(1 to 16) := "0123456789ABCDEF";
      variable r : string(1 to 5);
    begin
      for i in 0 to 3 loop
        if is_x(v(15 - 4*i downto 12 - 4*i)) then r(i + 1) := 'X';
        else r(i + 1) := H(to_integer(unsigned(v(15 - 4*i downto 12 - 4*i))) + 1); end if;
      end loop;
      r(5) := ' ';
      return r;
    end function;
  begin
    wait until rising_edge(clk);
    n := n + 1;
    if n mod 70000 = 0 and n / 70000 <= 8 then
      l((n / 70000 - 1) * 5 + 1 to (n / 70000) * 5) := hx(addr);
    end if;
    if vs = '1' and vs_q = '0' then
      report "CPU addr samples: " & l;
      n := 0; l := (others => ' ');
    end if;
    vs_q := vs;
  end process;

  -- ---- NMIs, SIO serial writes, CDTMV3 per frame ------------------------------------------
  sys_mon : process
    alias clk  is << signal .tb_atari_boot.dut.clk_sys : std_logic >>;
    alias vs   is << signal .tb_atari_boot.dut.vvs : std_logic >>;
    alias nmi  is << signal .tb_atari_boot.dut.core_i.atari.atari800xl.NMI_n : std_logic >>;
    alias addr is << signal .tb_atari_boot.dut.core_i.atari.atari800xl.CPU_ADDR : std_logic_vector(15 downto 0) >>;
    alias rwn  is << signal .tb_atari_boot.dut.core_i.atari.atari800xl.R_W_N : std_logic >>;
    alias cdo  is << signal .tb_atari_boot.dut.core_i.atari.atari800xl.CPU_DO : std_logic_vector(7 downto 0) >>;
    alias cmd  is << signal .tb_atari_boot.dut.core_i.sio_cmd : std_logic >>;
    variable nmis, cmds : natural := 0;
    variable cdt : integer := -1;
    variable nmi_q, vs_q, cmd_q : std_logic := '1';
  begin
    wait until rising_edge(clk);
    if nmi = '0' and nmi_q = '1' then nmis := nmis + 1; end if;
    if cmd = '0' and cmd_q = '1' then cmds := cmds + 1; end if;
    if rwn = '0' and addr = x"021C" then cdt := to_integer(unsigned(cdo)); end if;
    if vs = '1' and vs_q = '0' then
      report "frame: NMIs " & integer'image(nmis) & ", SIO command frames " & integer'image(cmds) &
             ", last CDTMV3 write " & integer'image(cdt);
      nmis := 0;
    end if;
    nmi_q := nmi; vs_q := vs; cmd_q := cmd;
  end process;

  fast : if G_FAST generate
    process
      alias atari_rst is << signal .tb_atari_boot.dut.atari_rst : std_logic >>;
      alias speed     is << signal .tb_atari_boot.dut.speed : std_logic_vector(5 downto 0) >>;
      alias vs        is << signal .tb_atari_boot.dut.vvs : std_logic >>;
      alias bl        is << signal .tb_atari_boot.dut.vbl : std_logic >>;
      alias rgb       is << signal .tb_atari_boot.dut.rgb : t_rgb24 >>;
      alias clk       is << signal .tb_atari_boot.dut.clk_sys : std_logic >>;
    begin
      wait for 100 us;                  -- OSD started, SRAM model preloaded
      atari_rst <= force '0';
      speed <= force "010000";
      report "FAST: Atari started early, CPU 16x";
      loop
        wait until rising_edge(clk);
        exit when bl = '0' and rgb /= x"000000";
      end loop;
      speed <= release;
      report "FAST: first picture, CPU back to the OSD setting";
      wait for 700 ms - now;            -- the OSD has started (about 0.5 s) and released the Atari
      atari_rst <= release;
      wait;
    end process;
  end generate;

  -- ---- output side: 720x576 frames -----------------------------------------------------
  out_dump : process
    alias clk   is << signal .tb_atari_boot.dut.clk_sys : std_logic >>;
    alias rgb   is << signal .tb_atari_boot.dut.vga_rgb : t_rgb24 >>;
    alias vsn   is << signal .tb_atari_boot.dut.vga_vs_n : std_logic >>;
    alias de    is << signal .tb_atari_boot.dut.video_i.de_o : std_logic >>;
    file f : cfile;
    variable frame, n, lines : natural := 0;
    variable vs_q : std_logic := '1';
    variable de_q : std_logic := '0';
    variable dumping : boolean := false;
    variable s : string(1 to 2);
    function hdr return string is
    begin
      return "P6" & LF & "720 576" & LF & "255" & LF;
    end function;
  begin
    wait until rising_edge(clk);
    if vsn = '0' and vs_q = '1' then           -- start of output VSYNC
      if dumping then
        file_close(f);
        report "OUT frame " & integer'image(frame) & ": " & integer'image(n) & " pixels, " &
               integer'image(lines) & " DE lines";
        dumping := false;
      end if;
      frame := frame + 1;
      if frame mod G_DUMP_EVERY = 0 then
        file_open(f, G_OUT & integer'image(frame) & ".ppm", write_mode);
        for i in hdr'range loop write(f, hdr(i)); end loop;
        dumping := true; n := 0; lines := 0;
      end if;
    end if;
    if dumping and de = '1' and n < 720 * 576 then
      write(f, character'val(to_integer(unsigned(rgb(23 downto 16)))));
      write(f, character'val(to_integer(unsigned(rgb(15 downto 8)))));
      write(f, character'val(to_integer(unsigned(rgb(7 downto 0)))));
      n := n + 1;
    end if;
    if de = '1' and de_q = '0' then lines := lines + 1; end if;
    vs_q := vsn; de_q := de;
  end process;

  -- ---- control --------------------------------------------------------------------------
  ctl : process
    alias atari_rst is << signal .tb_atari_boot.dut.atari_rst : std_logic >>;
    alias osd_on    is << signal .tb_atari_boot.dut.osd_on : std_logic >>;
    alias vs        is << signal .tb_atari_boot.dut.vvs : std_logic >>;
  begin
    wait until atari_rst = '1';
    report "OSD: Atari held in reset (boot ROM copy)";
    wait until atari_rst = '0';
    report "OSD: Atari released, osd_on=" & std_logic'image(osd_on);
    for i in 1 to G_FRAMES loop
      wait until vs = '1';
      wait until vs = '0';
    end loop;
    report "SRAM model errors: " & integer'image(sram_err);
    done <= true;
    std.env.finish;
  end process;
end architecture;
