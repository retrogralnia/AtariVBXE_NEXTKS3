-- Stress test of sram_tdm, in addition to tb_sram_tdm:
--   * clocks from the MMCM model with the settings of the real design
--   * port V against a real large_bram, compared in every cycle. The inputs carry garbage
--     until just before the controller samples them; in half of the cycles the address is a
--     function of v_rdata of the same cycle, 14.0 ns after v_rdata became valid
--   * port A with any byte address (also across 64 KB borders) and size, exact latency check
--   * port O concurrently, with a requester that drops o_req one cycle late, or keeps it for
--     the next access
--   * resets at random moments; no write strobe and released bus during reset
--   * pin checks: write timing, no FPGA/SRAM bus contention
--   * at the end every byte is read back through port O
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
library unisim;
use unisim.vcomponents.all;

entity tb_sram_tdm_stress is
  generic (
    G_TPD    : time    := 5.0 ns;
    G_CYCLES : natural := 60000;      -- clk_sys cycles of mixed traffic
    G_RESETS : natural := 40;
    G_SEED   : natural := 1
  );
end entity;

architecture sim of tb_sram_tdm_stress is
  signal clk50, fb, fbg, locked : std_ulogic := '0';
  signal raw : std_ulogic_vector(0 to 2);
  signal clk_sys, clk_mem, clk_cap : std_logic;
  signal rst : std_logic := '1';

  signal v_addr  : std_logic_vector(18 downto 0) := (others => '0');
  signal v_wdata, v_rdata : std_logic_vector(7 downto 0) := (others => '0');
  signal v_we, v_req, v_ready : std_logic := '0';
  signal a_req, a_rd, a_wr, a_w8, a_w16, a_w32, a_complete : std_logic := '0';
  signal a_addr  : std_logic_vector(24 downto 0) := (others => '0');
  signal a_wdata, a_rdata : std_logic_vector(31 downto 0) := (others => '0');
  signal o_req, o_we, o_ack : std_logic := '0';
  signal o_addr  : std_logic_vector(21 downto 0) := (others => '0');
  signal o_wdata, o_rdata : std_logic_vector(7 downto 0) := (others => '0');

  signal ram_addr : std_logic_vector(20 downto 0);
  signal ram_data : std_logic_vector(15 downto 0);
  signal cs_n, oe_n, we_n, lb_n, ub_n : std_logic;
  signal sram_err : natural;

  signal bram_we, bram_ready : std_logic := '0';
  signal v_refused : std_logic := '0';                     -- write request during reset
  signal bram_q  : std_logic_vector(7 downto 0);

  signal go, stop, a_end, o_end, v_end : boolean := false;
  signal quiet : boolean := false;                         -- reset is active or just over
  signal e_a, e_o, e_v, e_p, e_r : natural := 0;
  signal n_a, n_o, n_v, n_chain : natural := 0;

  type t_bytes is array (0 to 2**22 - 1) of integer range 0 to 255;
  shared variable expect : t_bytes := (others => 0);       -- physical memory, ports A and O

  -- (core start, physical start, size) in 64 KB units, from the table of the specification
  type t_window is record
    core, phys, len : natural;
  end record;
  type t_windows is array (natural range <>) of t_window;
  constant C_WIN : t_windows := (
    (16#00#, 16#00#, 17), (16#70#, 16#11#, 1), (16#48#, 16#12#, 2), (16#4A#, 16#14#, 1),
    (16#78#, 16#15#, 1), (16#7A#, 16#16#, 2), (16#80#, 16#20#, 16), (16#90#, 16#3C#, 4));

  function lookup(core : natural) return natural is
  begin
    for i in C_WIN'range loop
      if core / 65536 >= C_WIN(i).core and core / 65536 < C_WIN(i).core + C_WIN(i).len then
        return core + (C_WIN(i).phys - C_WIN(i).core) * 65536;
      end if;
    end loop;
    report "address outside of the windows" severity failure;
    return 0;
  end function;

  procedure draw(s1, s2 : inout positive; n : in positive; r : out natural) is
    variable u : real;
  begin
    uniform(s1, s2, u);
    r := integer(floor(u * real(n))) mod n;
  end procedure;

  function slv(v, n : natural) return std_logic_vector is
  begin
    return std_logic_vector(to_unsigned(v, n));
  end function;
begin
  clk50 <= not clk50 after 10 ns;
  mmcm_i : MMCME2_BASE
    generic map (CLKIN1_PERIOD => 20.0, DIVCLK_DIVIDE => 2, CLKFBOUT_MULT_F => 45.375,
                 CLKOUT0_DIVIDE_F => 40.0, CLKOUT1_DIVIDE => 10, CLKOUT2_DIVIDE => 10, CLKOUT2_PHASE => 112.5)
    port map (CLKIN1 => clk50, CLKFBIN => fbg, CLKFBOUT => fb, CLKOUT0 => raw(0), CLKOUT1 => raw(1), CLKOUT2 => raw(2),
              LOCKED => locked, PWRDWN => '0', RST => '0');
  b_f : BUFG port map (I => fb, O => fbg);
  b_0 : BUFG port map (I => raw(0), O => clk_sys);
  b_1 : BUFG port map (I => raw(1), O => clk_mem);
  b_2 : BUFG port map (I => raw(2), O => clk_cap);

  dut : entity work.sram_tdm
    port map (
      clk_sys => clk_sys, clk_mem => clk_mem, clk_cap => clk_cap, rst => rst,
      v_addr => v_addr, v_wdata => v_wdata, v_we => v_we, v_req => v_req, v_ready => v_ready, v_rdata => v_rdata,
      a_req => a_req, a_rd => a_rd, a_wr => a_wr, a_addr => a_addr, a_wdata => a_wdata,
      a_w8 => a_w8, a_w16 => a_w16, a_w32 => a_w32, a_rdata => a_rdata, a_complete => a_complete,
      o_req => o_req, o_we => o_we, o_addr => o_addr, o_wdata => o_wdata, o_rdata => o_rdata, o_ack => o_ack,
      ram_addr_o => ram_addr, ram_data_io => ram_data, ram_cs_n_o => cs_n, ram_oe_n_o => oe_n,
      ram_we_n_o => we_n, ram_lb_n_o => lb_n, ram_ub_n_o => ub_n);

  sram : entity work.is61wv204816_model
    generic map (G_TPD => G_TPD)
    port map (addr => ram_addr, dq => ram_data, cs_n => cs_n, oe_n => oe_n, we_n => we_n, lb_n => lb_n, ub_n => ub_n,
              errors => sram_err);

  bram_we <= v_we and v_req and not v_refused;
  bram : entity work.large_bram
    port map (clk => clk_sys, reset_n => '1', data => v_wdata, address => v_addr, req => v_req, we => bram_we,
              ready => bram_ready, q => bram_q);

  -- ---- control: start, resets, end --------------------------------------------------------
  p_ctl : process
    variable s1 : positive := 11 + G_SEED;
    variable s2 : positive := 77;
    variable r, len, tot : natural;
  begin
    wait until locked = '1';
    for i in 1 to 8 loop wait until rising_edge(clk_sys); end loop;
    rst <= '0';
    for i in 1 to 4 loop wait until rising_edge(clk_sys); end loop;
    go <= true;
    for k in 1 to G_RESETS loop
      draw(s1, s2, 2 * G_CYCLES / (G_RESETS + 1), r);
      for i in 0 to r loop wait until rising_edge(clk_sys); end loop;
      draw(s1, s2, 35, r);
      wait for r * 1 ns;                                   -- reset_sync asserts asynchronously
      quiet <= true;
      rst   <= '1';
      draw(s1, s2, 12, len);
      for i in 0 to len + 5 loop wait until rising_edge(clk_sys); end loop;
      rst   <= '0';
      for i in 1 to 4 loop wait until rising_edge(clk_sys); end loop;
      quiet <= false;
    end loop;
    for i in 0 to G_CYCLES / (G_RESETS + 1) loop wait until rising_edge(clk_sys); end loop;
    stop <= true;
    wait until o_end;
    wait until rising_edge(clk_sys);
    tot := e_a + e_o + e_v + e_p + e_r + sram_err;
    report "accesses: A " & integer'image(n_a) & ", O " & integer'image(n_o) & ", V " & integer'image(n_v) &
           " (" & integer'image(n_chain) & " with an address made from v_rdata)";
    report "errors: A " & integer'image(e_a) & ", O " & integer'image(e_o) & ", V " & integer'image(e_v) &
           ", pins " & integer'image(e_p) & ", reset " & integer'image(e_r) & ", SRAM model " & integer'image(sram_err);
    if tot = 0 and n_a > G_CYCLES / 20 and n_o > G_CYCLES / 40 and n_v > G_CYCLES / 3 then
      report "TB_SRAM_TDM_STRESS: PASS";
    else
      report "TB_SRAM_TDM_STRESS: FAIL" severity failure;
    end if;
    std.env.finish;
  end process;

  -- ---- reset behaviour ----------------------------------------------------------------------
  p_rst : process
    alias tri is << signal dut.pad_tri : std_logic_vector(15 downto 0) >>;
  begin
    wait until rst = '1';
    -- one edge to take the reset over, one period to let a running write finish
    wait until rising_edge(clk_sys);
    wait until rising_edge(clk_sys);
    wait until rising_edge(clk_sys);
    while rst = '1' loop
      wait on we_n, tri, clk_sys, rst;
      if rst = '1' and (we_n /= '1' or tri /= x"FFFF") then
        report "write activity during reset" severity error;
        e_r <= e_r + 1;
      end if;
    end loop;
  end process;

  -- ---- pins ---------------------------------------------------------------------------------
  p_pins : process
    alias tri is << signal dut.pad_tri : std_logic_vector(15 downto 0) >>;
    alias dat is << signal dut.pin_data : std_logic_vector(15 downto 0) >>;
    variable t_adr, t_fall, t_rise, t_oe_up, t_on, t_dat : time := 0 ns;
    variable e : natural := 0;
    procedure need(ok : boolean; txt : string) is
    begin
      if not ok then
        report "pins: " & txt severity error;
        e := e + 1;
      end if;
    end procedure;
  begin
    wait on ram_addr, lb_n, ub_n, oe_n, we_n, tri, dat;
    wait for 1 fs;                                         -- let all deltas of this instant settle
    if go then
      need(not is_x(ram_addr & lb_n & ub_n & oe_n & we_n & cs_n), "undefined control output");
      if ram_addr'last_event = 1 fs or lb_n'last_event = 1 fs or ub_n'last_event = 1 fs then
        t_adr := now;
        need(we_n = '1' and now - t_rise > 4 ns, "address or lanes change too close to WE");
      end if;
      if dat'last_event = 1 fs then
        t_dat := now;
        need(now - t_rise > 4 ns, "data hold");
      end if;
      if tri'last_event = 1 fs then
        need(tri = x"0000" or tri = x"FFFF", "data pins not switched together");
        if tri = x"0000" then
          t_on := now;
          need(oe_n = '1' and now - t_oe_up > 4.3 ns, "contention: FPGA drives before the SRAM is off");
        else
          need(now - t_rise > 4 ns, "data released too early");
        end if;
      end if;
      if oe_n'last_event = 1 fs then
        if oe_n = '1' then t_oe_up := now; end if;
        need(oe_n = '1' or tri = x"FFFF", "contention: SRAM enabled while the FPGA drives");
      end if;
      if we_n'last_event = 1 fs then
        if we_n = '0' then
          t_fall := now;
          need(now - t_adr > 4.3 ns, "address setup");
          need(oe_n = '1', "OE low during a write");
        else
          t_rise := now;
          need(now - t_fall > 8.8 ns and now - t_fall < 8.9 ns, "WE width");
          need(now - t_on > 8.7 ns and now - t_dat > 8.7 ns and tri = x"0000", "data setup");
        end if;
      end if;
    end if;
    e_p <= e;
  end process;

  -- ---- port V ---------------------------------------------------------------------------------
  p_v : process
    variable s1 : positive := 5 + G_SEED;
    variable s2 : positive := 1234;
    variable r, k, base : natural;
    variable ad  : unsigned(18 downto 0) := (others => '0');
    variable e   : natural := 0;
    variable seen : std_logic_vector(7 downto 0);
    variable ok  : natural := 0;                           -- valid cycles since the last reset
    variable in_rst : natural := 0;
  begin
    if not go then wait until go; end if;
    loop
      wait until rising_edge(clk_sys);
      -- what the core registers with this edge
      if ok >= 2 then
        if v_rdata /= bram_q or v_ready /= bram_ready then
          report "V: got " & to_hstring(v_rdata) & " block RAM " & to_hstring(bram_q) severity error;
          e := e + 1;
        end if;
      end if;
      e_v <= e;
      exit when stop;
      if quiet then
        ok := 0;
        -- from the second reset cycle on ask for writes; the controller must refuse them
        if rst = '1' then in_rst := in_rst + 1; else in_rst := 0; end if;
        v_req <= '1' when in_rst > 1 else '0';
        v_refused <= '1' when in_rst > 1 else '0';
        v_we  <= '1';
        next;
      end if;
      ok := ok + 1;
      in_rst := 0;
      v_refused <= '0';

      -- garbage at the start of the cycle
      wait for 1 ns;
      draw(s1, s2, 2**19, r);
      v_addr  <= slv(r, 19);
      v_wdata <= not v_wdata;
      v_req   <= '1';
      v_we    <= '1';
      -- v_rdata: 2.755 ns after E1 = 11.57 ns after the clk_sys edge
      wait for 10.65 ns;
      seen := v_rdata;
      if ok >= 2 and seen /= bram_q then
        report "V: v_rdata late" severity error; e := e + 1;
      end if;
      draw(s1, s2, 2, k);
      if k = 0 then
        -- pointer chase inside 512 bytes: 14.0 ns of logic
        ad := to_unsigned(16#12300#, 19);
        ad(7 downto 0) := unsigned(seen) + 1;
        ad(8) := seen(0) xor seen(3);
        wait for 14.0 ns;
        if quiet then v_req <= '0'; ok := 0; next; end if;
        n_chain <= n_chain + 1;
      else
        draw(s1, s2, 16, r);
        base := 16#12300#;
        if r = 0 then base := 0; elsif r = 1 then base := 16#7FE00#; end if;
        draw(s1, s2, 512, r);
        ad := to_unsigned(base + r, 19);
        wait for 14.0 ns;
        if quiet then v_req <= '0'; ok := 0; next; end if;
      end if;
      v_addr <= std_logic_vector(ad);
      draw(s1, s2, 256, r);
      v_wdata <= slv(r, 8);
      draw(s1, s2, 10, r);
      v_req <= '1' when r /= 0 else '0';
      draw(s1, s2, 3, r);
      v_we <= '1' when r = 0 else '0';
      n_v <= n_v + 1;
    end loop;
    v_req <= '0'; v_we <= '0';
    v_end <= true;
    wait;
  end process;

  -- ---- port A ---------------------------------------------------------------------------------
  p_a : process
    variable s1 : positive := 3 + G_SEED;
    variable s2 : positive := 4321;
    variable r, w, off, ca, n, beats, cyc : natural;
    variable d, got, keep : std_logic_vector(31 downto 0);
    variable wr, repeat, have_keep : boolean := false;
    variable e  : natural := 0;
  begin
    if not go then wait until go; end if;
    main : loop
      exit when stop and not repeat;
      if quiet then
        wait until not quiet;
        wait until rising_edge(clk_sys);
        have_keep := false;
        next;
      end if;
      if not repeat then                                   -- a write cut by a reset is done again
        draw(s1, s2, C_WIN'length, w);
        draw(s1, s2, 4, r);
        case r is
          when 0 =>      off := 0;                         -- start of the window
          when 1 =>      off := C_WIN(w).len * 65536 - 260;
          when 2 =>      off := (C_WIN(w).len / 2) * 65536;    -- around a 64 KB border
                         if off > 0 then off := off - 128; end if;
          when others => off := 16#5500#;
        end case;
        draw(s1, s2, 256, r);
        if r < 32 and off mod 256 = 128 then r := 125 + r mod 3; end if;   -- cross the border
        ca := C_WIN(w).core * 65536 + off + r;
        draw(s1, s2, 3, r);
        n := 2 ** r;
        for b in 0 to 3 loop
          draw(s1, s2, 256, r);
          d(8 * b + 7 downto 8 * b) := slv(r, 8);
        end loop;
        draw(s1, s2, 5, r);
        wr := r < 2;
      end if;
      repeat := false;
      beats := (ca mod 2 + n + 1) / 2;

      a_req   <= '1';
      a_addr  <= slv(ca, 25);
      a_wdata <= d;
      a_wr    <= '1' when wr else '0';
      a_rd    <= '0' when wr else '1';
      a_w8    <= '1' when n = 1 else '0';
      a_w16   <= '1' when n = 2 else '0';
      a_w32   <= '1' when n = 4 else '0';
      wait for 1 ns;
      if a_complete /= '0' then
        report "A: complete not low in the request cycle" severity error; e := e + 1;
      end if;
      wait until rising_edge(clk_sys);
      if have_keep and a_rdata /= keep then
        report "A: read data not stable" severity error; e := e + 1;
      end if;
      a_req   <= '0';
      a_addr  <= (others => 'X');
      a_wdata <= (others => 'X');
      a_wr <= 'X'; a_rd <= 'X'; a_w8 <= 'X'; a_w16 <= 'X'; a_w32 <= 'X';
      cyc := 0;
      loop
        wait until rising_edge(clk_sys);
        cyc := cyc + 1;
        exit when a_complete = '1' or quiet;
        if cyc > 20 then
          report "A: access lost" severity failure;
        end if;
      end loop;
      if quiet then
        repeat := wr;
        have_keep := false;
        next main;
      end if;
      -- cyc = 2: complete is high in the second cycle after the request cycle
      if cyc /= beats + 1 then
        report "A: latency " & integer'image(cyc) & " for " & integer'image(beats) & " beats" severity error;
        e := e + 1;
      end if;
      got := a_rdata;
      for b in 0 to n - 1 loop
        if wr then
          expect(lookup(ca + b)) := to_integer(unsigned(d(8 * b + 7 downto 8 * b)));
        elsif to_integer(unsigned(got(8 * b + 7 downto 8 * b))) /= expect(lookup(ca + b)) then
          report "A: read " & to_hstring(slv(ca, 28)) & " size " & integer'image(n) & " got " & to_hstring(got)
            severity error;
          e := e + 1;
        end if;
      end loop;
      n_a <= n_a + 1;
      e_a <= e;
      keep := got; have_keep := true;
      draw(s1, s2, 6, r);
      for i in 1 to r - 1 loop wait until rising_edge(clk_sys); end loop;
    end loop;
    a_end <= true;
    wait;
  end process;

  -- ---- port O: disk area and blocks of the core windows that port A does not touch ------------
  p_o : process
    variable s1 : positive := 9 + G_SEED;
    variable s2 : positive := 999;
    variable r, ad, val, tmo : natural;
    variable wr, repeat, held : boolean := false;
    variable e : natural := 0;
    variable keep : std_logic_vector(7 downto 0);
    variable cut : boolean;

    procedure access_o(adr : natural; write : boolean; data : natural; late : natural; aborted : out boolean) is
    begin
      aborted := false;
      o_req   <= '1';
      o_we    <= '1' when write else '0';
      o_addr  <= slv(adr, 22);
      o_wdata <= slv(data, 8);
      tmo := 0;
      loop
        wait until rising_edge(clk_sys);
        exit when o_ack = '1' or quiet;
        tmo := tmo + 1;
        if tmo > 2000 then report "O: no acknowledge" severity failure; end if;
      end loop;
      if quiet then
        aborted := true;
        o_req <= '0';
      elsif late > 0 then
        if late = 2 then wait until rising_edge(clk_sys); end if;
        o_req <= '0'; o_we <= 'X'; o_addr <= (others => 'X');
        -- the access must not run twice
        for i in 1 to 6 loop
          wait until rising_edge(clk_sys);
          if o_ack = '1' then report "O: served twice" severity error; e := e + 1; end if;
        end loop;
      end if;
    end procedure;
  begin
    if not go then wait until go; end if;
    loop
      exit when stop and not repeat;
      if quiet then
        wait until not quiet;
        wait until rising_edge(clk_sys);
        next;
      end if;
      if not repeat then
        draw(s1, s2, 512, r);
        ad := 16#300000# + r;
        draw(s1, s2, 4, tmo);
        if tmo = 0 then ad := 16#3BFE00# + r; elsif tmo = 1 then ad := 16#009000# + r; end if;
        draw(s1, s2, 256, val);
        draw(s1, s2, 2, r);
        wr := r = 0;
      end if;
      draw(s1, s2, 3, r);
      access_o(ad, wr, val, r, cut);
      repeat := cut and wr;
      if not cut then
        n_o <= n_o + 1;
        if wr then
          expect(ad) := val;
        elsif to_integer(unsigned(o_rdata)) /= expect(ad) then
          report "O: read mismatch at " & to_hstring(slv(ad, 24)) severity error; e := e + 1;
        end if;
      end if;
      e_o <= e;
    end loop;
    o_req <= '0';
    if not (a_end and v_end) then wait until a_end and v_end; end if;

    -- read back everything that was in use, plus the neighbours of the windows
    for w in C_WIN'range loop
      for part in 0 to 3 loop
        ad := C_WIN(w).phys * 65536;
        case part is
          when 0 =>      null;
          when 1 =>      ad := ad + C_WIN(w).len * 65536 - 260;
          when 2 =>      if C_WIN(w).len > 1 then ad := ad + (C_WIN(w).len / 2) * 65536 - 128; end if;
          when others => ad := ad + 16#5500#;
        end case;
        for i in 0 to 259 loop
          exit when ad + i > 16#3FFFFF#;
          access_o(ad + i, false, 0, 0, cut);
          if to_integer(unsigned(o_rdata)) /= expect(ad + i) then
            report "final check: mismatch at " & to_hstring(slv(ad + i, 24)) severity error; e := e + 1;
          end if;
        end loop;
      end loop;
    end loop;
    for i in 0 to 1023 loop
      ad := 16#300000# + i;
      if i >= 512 then ad := 16#3BFE00# + i - 512; end if;
      access_o(ad, false, 0, 0, cut);
      if to_integer(unsigned(o_rdata)) /= expect(ad) then
        report "final check: mismatch at " & to_hstring(slv(ad, 24)) severity error; e := e + 1;
      end if;
    end loop;
    o_req <= '0';
    e_o <= e;
    wait until rising_edge(clk_sys);
    o_end <= true;
    wait;
  end process;
end architecture;
