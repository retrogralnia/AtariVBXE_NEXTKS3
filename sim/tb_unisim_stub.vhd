-- Self-check of sim/unisim_stub: project clock set (frequency, edge alignment, phase),
-- 10:1 serialiser pair, ODDR, IOBUF, ICAPE2 packet decoding (see the log for the latter).
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
library unisim;
use unisim.vcomponents.all;

entity tb_unisim_stub is
end entity;

architecture sim of tb_unisim_stub is
  signal clk50, fb, fbg, locked, rst : std_ulogic := '0';
  signal raw, ck : std_ulogic_vector(0 to 5);
  alias c_sys : std_ulogic is ck(0);
  alias c_mem : std_ulogic is ck(1);
  alias c_cap : std_ulogic is ck(2);
  alias c_ser : std_ulogic is ck(3);
  alias c_icap : std_ulogic is ck(4);
  signal sample : std_ulogic := '0';
  signal errors_ck, errors_ser, errors_io : natural := 0;

  signal word   : std_logic_vector(9 downto 0) := (others => '0');
  signal sh1, sh2, oq, ser_rst, dp, dn : std_ulogic;
  signal qd     : std_ulogic;
  signal pad    : std_logic;
  signal t, o   : std_ulogic := '1';
  signal icap_i : std_logic_vector(31 downto 0) := (others => '1');
  signal icap_n : std_ulogic := '1';

  function swap(w : std_logic_vector(31 downto 0)) return std_logic_vector is
    variable r : std_logic_vector(31 downto 0);
  begin
    for k in 0 to 31 loop
      r(k) := w((k / 8) * 8 + 7 - k mod 8);
    end loop;
    return r;
  end function;
begin
  clk50 <= not clk50 after 10 ns;

  mmcm_i : MMCME2_BASE
    generic map (CLKIN1_PERIOD => 20.0, DIVCLK_DIVIDE => 2, CLKFBOUT_MULT_F => 45.375,
                 CLKOUT0_DIVIDE_F => 40.0, CLKOUT1_DIVIDE => 10, CLKOUT2_DIVIDE => 10, CLKOUT2_PHASE => 112.5,
                 CLKOUT3_DIVIDE => 8, CLKOUT4_DIVIDE => 80, CLKOUT5_DIVIDE => 40, CLKOUT5_PHASE => 33.75)
    port map (CLKIN1 => clk50, CLKFBIN => fbg, CLKFBOUT => fb, CLKOUT0 => raw(0), CLKOUT1 => raw(1), CLKOUT2 => raw(2),
              CLKOUT3 => raw(3), CLKOUT4 => raw(4), CLKOUT5 => raw(5), LOCKED => locked, PWRDWN => '0', RST => rst);
  fb_g : BUFG port map (I => fb, O => fbg);
  g : for k in 0 to 5 generate
    b : BUFG port map (I => raw(k), O => ck(k));
  end generate;

  -- every clk_sys edge must coincide (same time, same delta) with a clk_mem and a clk_ser edge
  process (c_sys)
    variable t_old : time := 0 ns;
  begin
    if rising_edge(c_sys) and locked = '1' then
      if not (rising_edge(c_mem) and rising_edge(c_ser)) then
        report "edges not aligned" severity error; errors_ck <= errors_ck + 1;
      end if;
      if t_old > 0 ns and abs(now - t_old - 35.261708 ns) > 2 fs then
        report "clk_sys period " & time'image(now - t_old) severity error; errors_ck <= errors_ck + 1;
      end if;
      if abs(c_cap'last_event - (8.815427 ns - 2.754821 ns) + 4.407713 ns) > 10 fs then
        report "clk_cap phase " & time'image(c_cap'last_event) severity error; errors_ck <= errors_ck + 1;
      end if;
      t_old := now;
    end if;
  end process;
  process (ck(5))
  begin
    if rising_edge(ck(5)) and locked = '1' and abs(c_sys'last_event - 3.305785 ns) > 10 fs then
      report "clk_ph phase " & time'image(c_sys'last_event) severity error;
    end if;
  end process;

  ser_rst <= not locked;
  m : OSERDESE2
    generic map (DATA_WIDTH => 10, DATA_RATE_TQ => "SDR", TRISTATE_WIDTH => 1, SERDES_MODE => "MASTER")
    port map (OQ => oq, CLK => c_ser, CLKDIV => c_sys, D1 => word(0), D2 => word(1), D3 => word(2), D4 => word(3),
              D5 => word(4), D6 => word(5), D7 => word(6), D8 => word(7), OCE => '1', RST => ser_rst,
              SHIFTIN1 => sh1, SHIFTIN2 => sh2, T1 => '0', T2 => '0', T3 => '0', T4 => '0', TBYTEIN => '0', TCE => '0');
  s : OSERDESE2
    generic map (DATA_WIDTH => 10, DATA_RATE_TQ => "SDR", TRISTATE_WIDTH => 1, SERDES_MODE => "SLAVE")
    port map (SHIFTOUT1 => sh1, SHIFTOUT2 => sh2, CLK => c_ser, CLKDIV => c_sys, D1 => '0', D2 => '0', D3 => word(8),
              D4 => word(9), D5 => '0', D6 => '0', D7 => '0', D8 => '0', OCE => '1', RST => ser_rst,
              SHIFTIN1 => '0', SHIFTIN2 => '0', T1 => '0', T2 => '0', T3 => '0', T4 => '0', TBYTEIN => '0', TCE => '0');
  ob : OBUFDS port map (I => oq, O => dp, OB => dn);

  -- serial check: a framed word (single one in a long run of zeros) and random-like data behind it
  process
    type t_w is array (natural range <>) of std_logic_vector(9 downto 0);
    constant W : t_w := ("0000000001", "1101001110", "0010110101", "1111100000", "1000000000", "0101100111");
    variable e : natural := 0;
  begin
    wait until locked = '1';
    for k in 1 to 5 loop wait until rising_edge(c_sys); end loop;
    for k in W'range loop
      word <= W(k);
      wait until rising_edge(c_sys);
    end loop;
    word <= (others => '0');
    wait;
  end process;
  process
    type t_w is array (natural range <>) of std_logic_vector(9 downto 0);
    constant W : t_w := ("0000000001", "1101001110", "0010110101", "1111100000", "1000000000", "0101100111");
    variable e : natural := 0;
  begin
    wait until dp = '1';
    wait for 1.763 ns;
    for k in W'range loop
      for b in 0 to 9 loop
        if dp /= W(k)(b) or dn = dp then
          report "serial bit " & integer'image(k) & "." & integer'image(b) severity error; e := e + 1;
        end if;
        wait for 3.526171 ns;
      end loop;
    end loop;
    errors_ser <= e;
    sample <= '1';
    wait;
  end process;

  dd : ODDR generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1')
    port map (Q => qd, C => c_sys, CE => '1', D1 => '1', D2 => '0');
  io : IOBUF port map (IO => pad, I => '0', T => t, O => o);
  ic : ICAPE2 port map (O => open, CLK => c_icap, CSIB => icap_n, I => icap_i, RDWRB => icap_n);

  process
    type t_w is array (natural range <>) of std_logic_vector(31 downto 0);
    constant W : t_w := (x"FFFFFFFF", x"AA995566", x"20000000", x"30020001", x"00002200", x"30008001", x"0000000F",
                         x"20000000");
    variable e : natural := 0;
  begin
    wait until locked = '1';
    wait until rising_edge(c_sys);
    wait until rising_edge(c_sys);
    wait for 5 ns;
    if qd /= '1' then e := e + 1; report "ODDR first half" severity error; end if;
    wait for 18 ns;
    if qd /= '0' then e := e + 1; report "ODDR second half" severity error; end if;
    if pad /= 'Z' then e := e + 1; report "IOBUF not released" severity error; end if;
    t <= '0'; wait for 1 ns;
    if pad /= '0' or o /= '0' then e := e + 1; report "IOBUF not driving" severity error; end if;
    for k in W'range loop
      wait until falling_edge(c_icap);
      icap_n <= '0'; icap_i <= swap(W(k));
    end loop;
    wait until falling_edge(c_icap);
    icap_n <= '1';
    if sample /= '1' then wait until sample = '1'; end if;
    wait for 20 us;
    if errors_ck + errors_ser + e = 0 then
      report "TB_UNISIM_STUB: PASS";
    else
      report "TB_UNISIM_STUB: FAIL" severity failure;
    end if;
    std.env.finish;
  end process;
end architecture;
