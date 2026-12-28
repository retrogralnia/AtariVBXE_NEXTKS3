-- tb_atari_disk: the Atari (AltirraOS, screen on) boots from a disk at the chosen DISK SPEED.
-- The bench plays the drive at the registers of sio_handler, with the timing of the firmware. Every sector
-- must be asked for exactly once: a lost byte would make the OS repeat the command.
-- Needs build/sim/rom_110000.bin (python sim/mk_disk_rom.py). Run from the project root.
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity tb_atari_disk is
  generic (
    G_FAST    : natural := 8;                -- POKEY divisor of DISK SPEED: 0, 16, 8
    G_SECTORS : natural := 6;
    G_OS800   : boolean := false
  );
end entity;

architecture sim of tb_atari_disk is
  constant T : time := 4407 ps;              -- half a period of clk_mem
  signal clk_sys, clk_mem, clk_cap : std_logic := '0';
  signal stop : boolean := false;
  signal rst  : std_logic := '1';
  signal speed : std_logic_vector(5 downto 0) := "010000";
  signal cfg0 : std_logic_vector(7 downto 0) := x"01";
  signal ua : std_logic_vector(4 downto 0) := "00000";
  signal uen, uwr : std_logic := '0';
  signal uwd : std_logic_vector(7 downto 0) := x"00";
  signal uq  : std_logic_vector(15 downto 0);
  signal ram_addr : std_logic_vector(20 downto 0);
  signal ram_dq   : std_logic_vector(15 downto 0);
  signal ram_cs_n, ram_oe_n, ram_we_n, ram_lb_n, ram_ub_n : std_logic;
  signal sram_err : natural;
  signal rgb : t_rgb24;
  signal vs, blank  : std_logic;
  signal lit : natural := 0;                 -- lit pixels of the last frame
begin
  process                                    -- 4 clk_mem periods per clk_sys period
  begin
    while not stop loop
      clk_sys <= '1'; clk_mem <= '1'; wait for T; clk_mem <= '0'; wait for T;
      clk_mem <= '1'; wait for T; clk_mem <= '0'; wait for T;
      clk_sys <= '0'; clk_mem <= '1'; wait for T; clk_mem <= '0'; wait for T;
      clk_mem <= '1'; wait for T; clk_mem <= '0'; wait for T;
    end loop;
    wait;
  end process;
  clk_cap <= transport clk_mem after 2755 ps;
  cfg0(3) <= '1' when G_OS800 else '0';

  core : entity work.atari_next_core
    port map (
      clk_sys_i => clk_sys, clk_mem_i => clk_mem, clk_cap_i => clk_cap, rst_i => rst,
      atari_rst_i => '0', warm_rst_i => '0', pause_i => '0', osd_on_i => '0',
      cfg0_i => cfg0, cfg1_i => x"11", cfg2_i => x"00", speed_i => speed, cart1_i => x"00", cart2_i => x"00",
      pal_rgb_i => "000", pal_idx_i => x"00", pal_col_i => "0000000",
      zx_keys_i => (others => '0'), joy1_i => "00000", joy2_i => "00000", pot_lines_i => "0000",
      sio_fast_i => std_logic_vector(to_unsigned(G_FAST, 8)),
      ps2_clk_i => '1', ps2_dat_i => '1', ps2_nav_o => open, hot_cold_o => open,
      rgb_o => rgb, hs_o => open, vs_o => vs, blank_o => blank, audio_l_o => open, audio_r_o => open,
      o_req_i => '0', o_we_i => '0', o_addr_i => (others => '0'), o_wdata_i => x"00", o_rdata_o => open, o_ack_o => open,
      uart_addr_i => ua, uart_en_i => uen, uart_wr_i => uwr, uart_wdata_i => uwd, uart_rdata_o => uq,
      tape_data_i => (others => '0'), tape_wr_i => '0', tape_reset_i => '1',
      tape_empty_o => open, tape_full_o => open, tape_motor_o => open,
      ram_addr_o => ram_addr, ram_data_io => ram_dq, ram_cs_n_o => ram_cs_n, ram_oe_n_o => ram_oe_n,
      ram_we_n_o => ram_we_n, ram_lb_n_o => ram_lb_n, ram_ub_n_o => ram_ub_n);

  sram : entity work.is61wv204816_model
    generic map (G_INIT => "build/sim/rom_110000.bin", G_INIT_ADDR => 16#110000#)
    port map (addr => ram_addr, dq => ram_dq, cs_n => ram_cs_n, oe_n => ram_oe_n, we_n => ram_we_n,
              lb_n => ram_lb_n, ub_n => ram_ub_n, errors => sram_err);

  process (clk_sys)
    variable n : natural := 0;
    variable q : std_logic := '0';
  begin
    if rising_edge(clk_sys) then
      if blank = '0' and rgb /= x"000000" then n := n + 1; end if;
      if vs = '1' and q = '0' then
        lit <= n; report "frame, lit pixels " & integer'image(n); n := 0;
      end if;
      q := vs;
    end if;
  end process;

  -- progress: CPU address every 10 ms
  monitor : process
    alias addr is << signal .tb_atari_disk.core.atari.atari800xl.CPU_ADDR : std_logic_vector(15 downto 0) >>;
  begin
    wait for 10 ms;
    if stop then wait; end if;
    report "CPU at " & to_hstring(addr);
  end process;

  drive : process
    type t_cmd is array (0 to 4) of natural;
    variable c : t_cmd;
    variable r : std_logic_vector(15 downto 0);
    variable n, sum, m, d, sec, want, bad, reads, b : natural := 0;
    variable t0 : time := 0 ns;
    variable dq : natural := 93;
    variable stats : natural := 0;

    procedure put(a, v : natural) is
    begin
      wait until falling_edge(clk_sys);
      ua <= std_logic_vector(to_unsigned(a, 5)); uwd <= std_logic_vector(to_unsigned(v, 8)); uen <= '1'; uwr <= '1';
      wait until falling_edge(clk_sys);
      uen <= '0'; uwr <= '0';
    end procedure;
    procedure get(a : natural) is
    begin
      wait until falling_edge(clk_sys);
      ua <= std_logic_vector(to_unsigned(a, 5)); uen <= '1';
      wait until falling_edge(clk_sys);
      uen <= '0';
      wait until falling_edge(clk_sys);
      wait until falling_edge(clk_sys);
      r := uq;
    end procedure;
    procedure drain(gap : time) is
    begin
      loop get(1); exit when r(8) = '1'; end loop;
      wait for gap;
    end procedure;
    procedure tx(v : natural) is
    begin
      put(0, v);
      sum := sum + v;
      if sum > 255 then sum := sum - 255; end if;
    end procedure;
    -- boot sectors: load G_SECTORS sectors to $0700, then loop at $0706
    function sector(s, i : natural) return natural is
      type t_boot is array (0 to 8) of natural;
      constant B : t_boot := (0, G_SECTORS, 0, 7, 6, 7, 16#4C#, 6, 7);
    begin
      if s = 1 and i <= 8 then return B(i); end if;
      return (s * 53 + i * 7) mod 256;
    end function;
  begin
    wait for 1 us; rst <= '0';
    put(4, 93);
    want := 1;
    while want <= G_SECTORS loop
      -- command frame: bytes 1 to 5, then the entry for the end of the command
      n := 0;
      while n < 6 loop
        get(3);
        if r(8) = '1' then
          wait for 5 us;
          assert now < 3000 ms report "TB_ATARI_DISK: FAIL no command" severity failure;
        else
          get(2);
          b := to_integer(unsigned(r(14 downto 8)));   -- number of the byte in the command frame
          if n = 5 and b = 5 then n := 6;              -- end of the command
          elsif b = n + 1 and n < 5 then c(n) := to_integer(unsigned(r(7 downto 0))); n := b;
            speed <= "000001";               -- the OS has started: real CPU speed from here
          else n := 0; 
            if b > 0 then bad := bad + 1; end if;
            report "stray entry " & integer'image(b);
          end if;
        end if;
      end loop;
      get(4); m := to_integer(unsigned(r));
      if G_FAST = 0 or m >= 69 then d := 93; elsif m >= 37 then d := 45; else d := 29; end if;
      sum := 0;
      for i in 0 to 3 loop
        sum := sum + c(i);
        if sum > 255 then sum := sum - 255; end if;
      end loop;
      if sum /= c(4) then bad := bad + 1; report "command checksum" severity warning; end if;
      report "command " & integer'image(c(0)) & " " & integer'image(c(1)) & " sector " & integer'image(c(2)) &
             ", bit time " & integer'image(m) & ", lit pixels " & integer'image(lit);
      if c(0) = 16#31# then
        if d /= dq then put(4, d); wait for 100 us; dq := d; end if;   -- as siospd of the firmware
        put(0, 16#41#); drain(1600 us);
        put(0, 16#43#); drain(1000 us);
        sum := 0;
        if c(1) = 16#53# then
          stats := stats + 1;
          if stats > 1 then bad := bad + 1; report "status repeated" severity warning; end if;
          tx(0); tx(255); tx(224); tx(0);
        else
          sec := c(2);
          if sec /= want then
            bad := bad + 1; report "sector " & integer'image(sec) & " instead of " & integer'image(want) severity warning;
          end if;
          if sec = 1 and t0 = 0 ns then t0 := now; end if;
          for i in 0 to 127 loop tx(sector(sec, i)); end loop;
          reads := reads + 1;
          want := sec + 1;
        end if;
        put(0, sum);
        drain(0 us);
      end if;
    end loop;
    report integer'image(reads) & " sectors, " & integer'image((now - t0) / 1 us / G_SECTORS) & " us per sector";
    -- no further command: the last sector was taken as well
    for i in 0 to 2000 loop
      get(3);
      if r(8) = '0' then bad := bad + 1; report "sector repeated" severity warning; exit; end if;
      wait for 25 us;
    end loop;
    if lit < 1000 then bad := bad + 1; report "screen is off" severity warning; end if;
    if bad = 0 and sram_err = 0 and reads = G_SECTORS then report "TB_ATARI_DISK: PASS";
    else report "TB_ATARI_DISK: FAIL " & integer'image(bad) severity error; end if;
    stop <= true;
    std.env.finish;
  end process;
end architecture;
