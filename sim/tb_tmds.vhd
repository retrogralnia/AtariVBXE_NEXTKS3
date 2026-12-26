-- Test of tmds_channel: all 256 values from many disparity states, decoded with the sink algorithm
-- of HDMI 1.3a figure 5-8, compared with a direct model of figure 5-7, running disparity and
-- transition count checked; plus all control, TERC4 and guard codes against the published tables.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.tmds_pkg.all;

entity tb_tmds is
end entity;

architecture sim of tb_tmds is
  signal clk  : std_logic := '0';
  signal mode : t_tmds_mode := TM_CONTROL;
  signal data : std_logic_vector(7 downto 0) := x"00";
  signal sym  : t_symbol;
begin
  dut : entity work.tmds_channel
    port map (clk_i => clk, mode_i => mode, data_i => data, sym_o => sym);

  process
    variable cnt, max_cnt, min_cnt, total, lfsr_n : integer := 0;
    variable lfsr : unsigned(15 downto 0) := x"ACE1";

    procedure tick is
    begin
      wait for 10 ns; clk <= '1'; wait for 10 ns; clk <= '0'; wait for 1 ns;
    end procedure;

    function ones (v : std_logic_vector) return integer is
      variable n : integer := 0;
    begin
      for i in v'range loop if v(i) = '1' then n := n + 1; end if; end loop;
      return n;
    end function;

    -- figure 5-7, word for word, with cnt in full units
    procedure model (d : in std_logic_vector(7 downto 0); c : inout integer; q : out t_symbol) is
      variable m : std_logic_vector(8 downto 0);
      variable n1, n0 : integer;
    begin
      m(0) := d(0);
      if ones(d) > 4 or (ones(d) = 4 and d(0) = '0') then
        for i in 1 to 7 loop m(i) := m(i-1) xnor d(i); end loop;
        m(8) := '0';
      else
        for i in 1 to 7 loop m(i) := m(i-1) xor d(i); end loop;
        m(8) := '1';
      end if;
      n1 := ones(m(7 downto 0)); n0 := 8 - n1;
      if c = 0 or n1 = n0 then
        q(9) := not m(8); q(8) := m(8);
        if m(8) = '1' then q(7 downto 0) := m(7 downto 0); c := c + n1 - n0;
        else q(7 downto 0) := not m(7 downto 0); c := c + n0 - n1; end if;
      elsif (c > 0 and n1 > n0) or (c < 0 and n0 > n1) then
        q(9) := '1'; q(8) := m(8); q(7 downto 0) := not m(7 downto 0);
        if m(8) = '1' then c := c + 2; end if;
        c := c + n0 - n1;
      else
        q(9) := '0'; q(8) := m(8); q(7 downto 0) := m(7 downto 0);
        if m(8) = '0' then c := c - 2; end if;
        c := c + n1 - n0;
      end if;
    end procedure;

    procedure check (d : std_logic_vector(7 downto 0); q : t_symbol) is
      variable v, r : std_logic_vector(7 downto 0);
      variable ref  : t_symbol;
      variable tr   : integer := 0;
    begin
      v := q(7 downto 0);
      if q(9) = '1' then v := not v; end if;
      r(0) := v(0);
      for i in 1 to 7 loop
        r(i) := v(i) xor v(i-1);
        if q(8) = '0' then r(i) := not r(i); end if;
      end loop;
      assert r = d report "decoded value differs" severity failure;
      model(d, cnt, ref);
      assert q = ref report "symbol differs from figure 5-7" severity failure;
      for i in 1 to 9 loop if q(i) /= q(i-1) then tr := tr + 1; end if; end loop;
      assert tr <= 5 report "too many transitions" severity failure;
      total := total + ones(q) - (10 - ones(q));
      assert total = cnt report "running disparity differs" severity failure;
      if cnt > max_cnt then max_cnt := cnt; end if;
      if cnt < min_cnt then min_cnt := cnt; end if;
      lfsr_n := lfsr_n + 1;
    end procedure;

    type t_queue is array (0 to 1) of std_logic_vector(7 downto 0);
    variable queue : t_queue;

    procedure expect (m : t_tmds_mode; d : natural; q : std_logic_vector(9 downto 0)) is
    begin
      mode <= m; data <= std_logic_vector(to_unsigned(d, 8));
      tick; tick;
      assert sym = q report "fixed code " & integer'image(d) severity failure;
    end procedure;
  begin
    expect(TM_CONTROL, 0, "1101010100"); expect(TM_CONTROL, 1, "0010101011");
    expect(TM_CONTROL, 2, "0101010100"); expect(TM_CONTROL, 3, "1010101011");
    expect(TM_GUARD, 0, "0100110011");
    expect(TM_TERC4,  0, "1010011100"); expect(TM_TERC4,  1, "1001100011");
    expect(TM_TERC4,  2, "1011100100"); expect(TM_TERC4,  3, "1011100010");
    expect(TM_TERC4,  4, "0101110001"); expect(TM_TERC4,  5, "0100011110");
    expect(TM_TERC4,  6, "0110001110"); expect(TM_TERC4,  7, "0100111100");
    expect(TM_TERC4,  8, "1011001100"); expect(TM_TERC4,  9, "0100111001");
    expect(TM_TERC4, 10, "0110011100"); expect(TM_TERC4, 11, "1011000110");
    expect(TM_TERC4, 12, "1010001110"); expect(TM_TERC4, 13, "1001110001");
    expect(TM_TERC4, 14, "0101100011"); expect(TM_TERC4, 15, "1011000011");

    -- pass 0: 0..255 with 16 repeats of each; pass 1: 100000 random values
    for pass in 0 to 1 loop
      mode <= TM_CONTROL; data <= x"00"; tick; tick;
      cnt := 0; total := 0;
      mode <= TM_VIDEO;
      for n in 0 to 100001 loop
        exit when pass = 0 and n = 4098;
        queue(1) := queue(0);
        if pass = 0 then
          queue(0) := std_logic_vector(to_unsigned((n / 16) mod 256, 8));
        else
          lfsr := lfsr(14 downto 0) & (lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10));
          queue(0) := std_logic_vector(lfsr(10 downto 3));
        end if;
        data <= queue(0);
        tick;
        if n >= 1 then check(queue(1), sym); end if;
      end loop;
    end loop;
    report "TB_TMDS: PASS, " & integer'image(lfsr_n) & " symbols, disparity " &
           integer'image(min_cnt) & " to " & integer'image(max_cnt);
    wait;
  end process;
end architecture;
