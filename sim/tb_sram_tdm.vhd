-- ============================================================================
-- tb_sram_tdm: sram_tdm against the IS61WV204816 model
--   phase 1: OSD fills RAM / ROM / cart windows and VRAM with a pattern
--   phase 2: Atari port (random 8/16/32 bit reads and writes, remapped
--            addresses) and VBXE port (random read/write every cycle, BRAM
--            semantics checked cycle-exactly) run at the same time
--   phase 3: OSD reads back what the Atari and VBXE wrote
-- Generics: G_TPD (output delay), G_CAP (capture phase in ns), G_CYCLES
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_sram_tdm is
  generic (
    G_TPD    : time    := 5.0 ns;
    G_CAP    : time    := 2.75 ns;
    G_CYCLES : natural := 20000
  );
end entity;

architecture sim of tb_sram_tdm is
  constant P_MEM : time := 8.8105 ns;          -- 113.5 MHz

  signal clk_sys, clk_mem, clk_cap : std_logic := '0';
  signal rst : std_logic := '1';

  signal v_addr  : std_logic_vector(18 downto 0) := (others => '0');
  signal v_wdata : std_logic_vector(7 downto 0) := (others => '0');
  signal v_we, v_req, v_ready : std_logic := '0';
  signal v_rdata : std_logic_vector(7 downto 0);

  signal a_req, a_rd, a_wr, a_w8, a_w16, a_w32 : std_logic := '0';
  signal a_addr  : std_logic_vector(24 downto 0) := (others => '0');
  signal a_wdata : std_logic_vector(31 downto 0) := (others => '0');
  signal a_rdata : std_logic_vector(31 downto 0);
  signal a_complete : std_logic;

  signal o_req, o_we : std_logic := '0';
  signal o_addr  : std_logic_vector(21 downto 0) := (others => '0');
  signal o_wdata : std_logic_vector(7 downto 0) := (others => '0');
  signal o_rdata : std_logic_vector(7 downto 0);
  signal o_ack   : std_logic;

  signal ram_addr : std_logic_vector(20 downto 0);
  signal ram_data : std_logic_vector(15 downto 0);
  signal ram_cs_n, ram_oe_n, ram_we_n, ram_lb_n, ram_ub_n : std_logic;
  signal sram_err : natural;

  -- shadow of the physical SRAM (only the windows used here)
  type t_shadow is array (0 to 2**22-1) of integer range 0 to 255;
  shared variable shadow : t_shadow;   -- GHDL: plain shared variable (simulation only)

  signal done_a, done_v, phase2 : boolean := false;
  signal err_a, err_v, err_o : natural := 0;

  -- same mapping as sram_tdm.remap (reduced to the windows used here)
  function phys(a : natural) return natural is
  begin
    if a >= 16#900000# and a < 16#940000# then return 16#3C0000# + (a - 16#900000#); end if;  -- cart 2
    if a >= 16#800000# and a < 16#900000# then return 16#200000# + (a - 16#800000#); end if;  -- cart 1
    if a >= 16#700000# and a < 16#710000# then return 16#110000# + (a - 16#700000#); end if;
    return a;                                                                -- RAM
  end function;

  -- address windows (core space) used by the Atari port
  function core_addr(sel, off : natural) return natural is
  begin
    case sel is
      when 0 => return off mod 16#110000#;                       -- RAM incl. extended
      when 1 => return 16#700000# + (off mod 16#10000#);         -- ROM
      when 2 => return 16#800000# + (off mod 16#100000#);   -- cart 1 (address_decoder "010" & addr)
      when others => return 16#900000# + (off mod 16#40000#); -- cart 2 (addr bit 20 set)
    end case;
  end function;
begin

  -- clocks: clk_sys = clk_mem / 4, rising edges aligned; clk_cap = clk_mem + G_CAP
  process
  begin
    loop
      for i in 0 to 3 loop
        clk_mem <= '1';
        if i = 0 then clk_sys <= '1'; end if;
        if i = 2 then clk_sys <= '0'; end if;
        wait for P_MEM / 2;
        clk_mem <= '0';
        wait for P_MEM / 2;
      end loop;
    end loop;
  end process;
  clk_cap <= transport clk_mem after G_CAP;

  dut : entity work.sram_tdm
    port map (
      clk_sys => clk_sys, clk_mem => clk_mem, clk_cap => clk_cap, rst => rst,
      v_addr => v_addr, v_wdata => v_wdata, v_we => v_we, v_req => v_req,
      v_ready => v_ready, v_rdata => v_rdata,
      a_req => a_req, a_rd => a_rd, a_wr => a_wr, a_addr => a_addr, a_wdata => a_wdata,
      a_w8 => a_w8, a_w16 => a_w16, a_w32 => a_w32, a_rdata => a_rdata, a_complete => a_complete,
      o_req => o_req, o_we => o_we, o_addr => o_addr, o_wdata => o_wdata, o_rdata => o_rdata, o_ack => o_ack,
      ram_addr_o => ram_addr, ram_data_io => ram_data, ram_cs_n_o => ram_cs_n, ram_oe_n_o => ram_oe_n,
      ram_we_n_o => ram_we_n, ram_lb_n_o => ram_lb_n, ram_ub_n_o => ram_ub_n);

  sram : entity work.is61wv204816_model
    generic map (G_TPD => G_TPD)
    port map (addr => ram_addr, dq => ram_data, cs_n => ram_cs_n, oe_n => ram_oe_n,
              we_n => ram_we_n, lb_n => ram_lb_n, ub_n => ram_ub_n, errors => sram_err);

  -- ---------------------------------------------------------------------------
  -- OSD + Atari stimulus (clk_sys)
  -- ---------------------------------------------------------------------------
  process
    variable s1, s2 : positive := 7;
    variable r : real;
    variable sel, off, ca, pa, n, rnd : natural;
    variable we : boolean;
    variable d : std_logic_vector(31 downto 0);
    variable e : natural := 0;

    procedure osd_access(addr : natural; wr : boolean; data : natural; rd : out natural) is
    begin
      o_addr  <= std_logic_vector(to_unsigned(addr, 22));
      o_wdata <= std_logic_vector(to_unsigned(data, 8));
      o_we    <= '1' when wr else '0';
      o_req   <= '1';
      loop
        wait until rising_edge(clk_sys);
        exit when o_ack = '1';
      end loop;
      o_req <= '0';
      rd := to_integer(unsigned(o_rdata));
    end procedure;
    variable rd : natural;
  begin
    rst <= '1';
    for i in 1 to 10 loop wait until rising_edge(clk_sys); end loop;
    rst <= '0';
    for i in 1 to 10 loop wait until rising_edge(clk_sys); end loop;

    -- phase 1: OSD fill (small windows)
    for i in 0 to 255 loop
      for w in 0 to 4 loop
        case w is
          when 0 => pa := i;                                  -- RAM low
          when 1 => pa := 16#10FF00# + i;                     -- top of extended RAM
          when 2 => pa := 16#110000# + i;                     -- ROM
          when 3 => pa := 16#200000# + i;                     -- cart
          when others => pa := 16#180000# + i;                -- VRAM (via OSD)
        end case;
        osd_access(pa, true, (i * 7 + w * 31) mod 256, rd);
        shadow(pa) := (i * 7 + w * 31) mod 256;
      end loop;
    end loop;
    -- read back a few
    for i in 0 to 255 loop
      osd_access(16#110000# + i, false, 0, rd);
      if rd /= shadow(16#110000# + i) then
        report "OSD readback mismatch at " & integer'image(i) severity error; e := e + 1;
      end if;
    end loop;
    report "phase 1 (OSD fill/readback) done, errors " & integer'image(e);
    phase2 <= true;

    -- phase 2: random Atari accesses (VBXE runs in parallel)
    for k in 1 to G_CYCLES / 8 loop
      uniform(s1, s2, r); sel := integer(trunc(r * 4.0)) mod 4;
      uniform(s1, s2, r); off := integer(trunc(r * 256.0));
      if sel = 0 then
        uniform(s1, s2, r);
        if r > 0.5 then off := off + 16#10FF00#; end if;
      end if;
      ca := core_addr(sel, off);
      uniform(s1, s2, r); rnd := integer(trunc(r * 3.0));
      if rnd = 0 then n := 1; elsif rnd = 1 then n := 2; else n := 4; end if;
      if n = 4 then ca := ca - (ca mod 4); end if;
      if ca mod 16#10000# > 16#FFFC# then ca := ca - 4; end if;
      uniform(s1, s2, r); we := r < 0.4;
      for b in 0 to 3 loop
        uniform(s1, s2, r);
        d(8*b+7 downto 8*b) := std_logic_vector(to_unsigned(integer(trunc(r * 256.0)) mod 256, 8));
      end loop;

      a_addr  <= std_logic_vector(to_unsigned(ca, 25));
      a_wdata <= d;
      a_wr    <= '1' when we else '0';
      a_rd    <= '0' when we else '1';
      a_w8    <= '1' when n = 1 else '0';
      a_w16   <= '1' when n = 2 else '0';
      a_w32   <= '1' when n = 4 else '0';
      a_req   <= '1';
      wait until rising_edge(clk_sys);
      a_req   <= '0';
      loop
        wait until rising_edge(clk_sys);
        exit when a_complete = '1';
      end loop;
      for b in 0 to n-1 loop
        pa := phys(ca + b);
        if we then
          shadow(pa) := to_integer(unsigned(d(8*b+7 downto 8*b)));
        elsif to_integer(unsigned(a_rdata(8*b+7 downto 8*b))) /= shadow(pa) then
          report "ATARI read mismatch: core addr " & integer'image(ca) & " byte " & integer'image(b) &
                 " width " & integer'image(n) & " got " & integer'image(to_integer(unsigned(a_rdata(8*b+7 downto 8*b)))) &
                 " exp " & integer'image(shadow(pa)) severity error;
          e := e + 1;
        end if;
      end loop;
      -- random gap like the address decoder
      uniform(s1, s2, r);
      for g in 1 to integer(trunc(r * 4.0)) loop wait until rising_edge(clk_sys); end loop;
    end loop;
    err_a <= e;
    done_a <= true;

    wait until done_v;
    -- phase 3: OSD reads back RAM/ROM/cart/VRAM windows
    e := 0;
    for i in 0 to 255 loop
      for w in 0 to 4 loop
        case w is
          when 0 => pa := i;
          when 1 => pa := 16#10FF00# + i;
          when 2 => pa := 16#110000# + i;
          when 3 => pa := 16#200000# + i;
          when others => pa := 16#180000# + i;
        end case;
        osd_access(pa, false, 0, rd);
        if rd /= shadow(pa) then
          report "OSD final mismatch at " & integer'image(pa) & " got " & integer'image(rd) &
                 " exp " & integer'image(shadow(pa)) severity error;
          e := e + 1;
        end if;
      end loop;
    end loop;
    err_o <= e;
    wait until rising_edge(clk_sys);
    report "RESULT: atari errors " & integer'image(err_a) & ", vbxe errors " & integer'image(err_v) &
           ", osd errors " & integer'image(e) & ", sram timing errors " & integer'image(sram_err);
    if err_a = 0 and err_v = 0 and e = 0 and sram_err = 0 then
      report "TB_SRAM_TDM: PASS";
    else
      report "TB_SRAM_TDM: FAIL" severity failure;
    end if;
    std.env.finish;
  end process;

  -- ---------------------------------------------------------------------------
  -- VBXE stimulus: BRAM semantics, checked cycle by cycle
  -- ---------------------------------------------------------------------------
  process
    variable s1, s2 : positive := 99;
    variable r : real;
    variable a : natural;
    variable e : natural := 0;
    -- expectation pipeline: request driven after edge N is checked at edge N+2
    variable p1_req, p2_req, p1_rd, p2_rd : boolean := false;
    variable p1_exp, p2_exp : natural := 0;
    variable wr : boolean;
    variable dv : natural;
  begin
    wait until phase2;
    for c in 1 to G_CYCLES loop
      wait until rising_edge(clk_sys);
      -- check the request that was driven two edges ago
      if p2_req then
        if v_ready /= '1' then
          report "VBXE: ready missing" severity error; e := e + 1;
        end if;
        if p2_rd and to_integer(unsigned(v_rdata)) /= p2_exp then
          report "VBXE read mismatch: got " & integer'image(to_integer(unsigned(v_rdata))) &
                 " exp " & integer'image(p2_exp) severity error;
          e := e + 1;
        end if;
      end if;
      p2_req := p1_req; p2_rd := p1_rd; p2_exp := p1_exp;

      -- new request for this cycle
      uniform(s1, s2, r);
      if r < 0.85 then
        uniform(s1, s2, r); a := integer(trunc(r * 256.0));
        uniform(s1, s2, r); wr := r < 0.3;
        uniform(s1, s2, r); dv := integer(trunc(r * 256.0)) mod 256;
        v_addr  <= std_logic_vector(to_unsigned(a, 19));
        v_wdata <= std_logic_vector(to_unsigned(dv, 8));
        v_req   <= '1';
        v_we    <= '1' when wr else '0';
        if wr then
          shadow(16#180000# + a) := dv;
          p1_rd := false;
        else
          p1_rd := true;
          p1_exp := shadow(16#180000# + a);
        end if;
        p1_req := true;
      else
        v_req <= '0'; v_we <= '0';
        p1_req := false;
      end if;
      exit when done_a and c > 100;
    end loop;
    wait until rising_edge(clk_sys);
    v_req <= '0'; v_we <= '0';
    wait until rising_edge(clk_sys);
    wait until rising_edge(clk_sys);
    err_v <= e;
    done_v <= true;
    wait;
  end process;

end architecture;
