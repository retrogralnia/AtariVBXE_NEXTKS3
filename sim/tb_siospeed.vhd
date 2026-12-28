-- tb_siospeed: POKEY and sio_handler exchange command frames and sectors at every DISK SPEED.
-- The Atari side always programs the standard divisor $28, or a US Doubler divisor by itself.
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_siospeed is
end entity;

architecture sim of tb_siospeed is
  signal clk, rst_n, en179 : std_logic := '0';
  signal stop : boolean := false;
  signal fast : std_logic_vector(7 downto 0) := x"00";
  -- POKEY bus
  signal pa : std_logic_vector(3 downto 0) := x"0";
  signal pd, pq : std_logic_vector(7 downto 0) := x"00";
  signal pw : std_logic := '0';
  -- drive bus
  signal da : std_logic_vector(4 downto 0) := "00000";
  signal dd : std_logic_vector(7 downto 0) := x"00";
  signal dq : std_logic_vector(15 downto 0);
  signal den, dwr : std_logic := '0';
  signal to_atari, to_drive, sclk, command : std_logic := '1';
  signal cyc : natural := 0;                 -- machine cycles
begin
  clk <= not clk after 5 ns when not stop;

  process (clk)
    variable n : natural := 0;
  begin
    if rising_edge(clk) then
      en179 <= '0';
      n := (n + 1) mod 4;
      if n = 0 then en179 <= '1'; cyc <= cyc + 1; end if;
    end if;
  end process;

  atari : entity work.pokey
    port map (CLK => clk, ENABLE_179 => en179, ADDR => pa, DATA_IN => pd, WR_EN => pw, RESET_N => rst_n,
              keyboard_response => "11", POT_IN => x"00", SIO_IN1 => to_atari, SIO_FAST_DIV => fast,
              DATA_OUT => pq, SIO_OUT1 => to_drive, SIO_CLOCKOUT => sclk);

  drive : entity work.sio_handler
    port map (CLK => clk, ADDR => da, CPU_DATA_IN => dd, EN => den, WR_EN => dwr, RESET_N => rst_n,
              POKEY_ENABLE => en179, SIO_DATA_IN => to_atari, SIO_COMMAND => command,
              SIO_DATA_OUT => to_drive, SIO_CLK_OUT => sclk, DATA_OUT => dq);

  process
    variable errors : natural := 0;

    procedure chk(ok : boolean; what : string) is
    begin
      if not ok then errors := errors + 1; report "FAIL " & what severity warning; else report "ok   " & what; end if;
    end procedure;
    procedure poke(a : std_logic_vector(3 downto 0); d : std_logic_vector(7 downto 0)) is
    begin
      wait until falling_edge(clk);
      pa <= a; pd <= d; pw <= '1';
      wait until falling_edge(clk);
      pw <= '0';
    end procedure;
    procedure peek(a : std_logic_vector(3 downto 0); r : out std_logic_vector(7 downto 0)) is
    begin
      wait until falling_edge(clk);
      pa <= a;
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      r := pq;
    end procedure;
    procedure dput(a : natural; d : natural) is
    begin
      wait until falling_edge(clk);
      da <= std_logic_vector(to_unsigned(a, 5)); dd <= std_logic_vector(to_unsigned(d, 8)); den <= '1'; dwr <= '1';
      wait until falling_edge(clk);
      den <= '0'; dwr <= '0';
    end procedure;
    procedure dget(a : natural; r : out std_logic_vector(15 downto 0)) is
    begin
      wait until falling_edge(clk);
      da <= std_logic_vector(to_unsigned(a, 5)); den <= '1';
      wait until falling_edge(clk);
      den <= '0';
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      r := dq;
    end procedure;
    -- wait for an interrupt of POKEY and acknowledge it; bad = no interrupt in time
    procedure irq(bitno : natural; bad : inout boolean) is
      variable s : std_logic_vector(7 downto 0);
      variable t0 : natural;
      variable m : std_logic_vector(7 downto 0) := x"00";
    begin
      t0 := cyc; m(bitno) := '1';
      loop
        peek(x"E", s);
        exit when s(bitno) = '0';
        if cyc - t0 > 60000 then bad := true; exit; end if;
      end loop;
      poke(x"E", x"00"); poke(x"E", m);
    end procedure;
    function val(i : natural) return natural is
    begin
      return (i * 73 + 41 + i / 7) mod 256;
    end function;

    -- one read access: 5 command bytes to the drive, n bytes back; prog = divisor of the program
    procedure transfer(name : string; f, prog, want_div, n : natural) is
      variable r : std_logic_vector(15 downto 0);
      variable b : std_logic_vector(7 downto 0);
      variable bad : boolean := false;
      variable wrong, t0, m, d, bitc : natural := 0;
    begin
      fast <= std_logic_vector(to_unsigned(f, 8));
      poke(x"F", x"00"); poke(x"F", x"23"); poke(x"8", x"28");
      poke(x"4", std_logic_vector(to_unsigned(prog, 8))); poke(x"6", x"00"); poke(x"9", x"00");
      poke(x"E", x"00");
      command <= '0';
      wait for 100 us;
      poke(x"E", x"10");
      poke(x"D", std_logic_vector(to_unsigned(val(0), 8)));
      for i in 1 to 4 loop
        irq(4, bad);
        poke(x"D", std_logic_vector(to_unsigned(val(i), 8)));
      end loop;
      irq(4, bad);
      loop                                    -- transmission complete
        peek(x"E", b);
        exit when b(3) = '0';
      end loop;
      wait for 20 us;
      command <= '1';
      wait for 5 us;
      for i in 0 to 4 loop
        dget(3, r); if r(8) = '1' then bad := true; end if;
        dget(2, r);
        if to_integer(unsigned(r(7 downto 0))) /= val(i) or to_integer(unsigned(r(14 downto 8))) /= i + 1 then wrong := wrong + 1; end if;
      end loop;
      dget(2, r); dget(3, r);
      if r(8) /= '1' then bad := true; end if;
      dget(4, r); m := to_integer(unsigned(r));
      chk(not bad and wrong = 0, name & ": command frame");
      -- siospd of the firmware
      if f = 0 or m >= 69 then d := 93; elsif m >= 37 then d := 45; else d := 29; end if;
      chk(m >= want_div - 2 and m <= want_div + 2 and d = want_div, name & ": measured " & integer'image(m) & ", answer " & integer'image(d));

      poke(x"F", x"13"); poke(x"E", x"20");
      dput(4, d);
      wait for 20 us;
      t0 := cyc; wrong := 0; bad := false;
      for i in 0 to n - 1 loop
        if i < 200 then dput(0, val(i)); end if;
      end loop;
      for i in 0 to n - 1 loop
        if i + 200 < n then dput(0, val(i + 200)); end if;
        irq(5, bad);
        exit when bad;
        peek(x"D", b);
        if to_integer(unsigned(b)) /= val(i) then wrong := wrong + 1; end if;
      end loop;
      peek(x"F", b);
      if b(7) = '0' or b(5) = '0' then bad := true; end if;       -- framing error, overrun
      poke(x"A", x"00");
      bitc := (cyc - t0) / n;
      chk(not bad and wrong = 0, name & ": " & integer'image(n) & " bytes, " & integer'image(wrong) & " wrong");
      chk(bitc > 10 * (want_div + 1) - 12 and bitc < 10 * (want_div + 1) + 12, name & ": " & integer'image(bitc) & " cycles per byte");
    end procedure;

    -- time between two falling edges of the serial clock
    procedure period(name : string; audctl, f3, f4, skctl : std_logic_vector(7 downto 0); want : natural) is
      variable t0 : natural;
    begin
      poke(x"F", x"00"); poke(x"F", skctl); poke(x"8", audctl); poke(x"4", f3); poke(x"6", f4); poke(x"9", x"00");
      wait until falling_edge(sclk); wait until falling_edge(sclk);
      t0 := cyc;
      wait until falling_edge(sclk);
      chk(cyc - t0 >= want - 1 and cyc - t0 <= want + 1, name & ": clock period " & integer'image(cyc - t0));
    end procedure;
  begin
    wait for 100 ns; rst_n <= '1'; wait for 1 us;
    transfer("1X",            0, 40, 93, 129);
    transfer("1X 256",        0, 40, 93, 257);
    transfer("2X",           16, 40, 45, 129);
    transfer("2X 256",       16, 40, 45, 257);
    transfer("3X",            8, 40, 29, 129);
    transfer("3X 256",        8, 40, 29, 257);
    transfer("US Doubler 16", 16, 16, 45, 257);
    transfer("US Doubler 8",   8,  8, 29, 257);
    fast <= x"08";
    period("disk 3X",               x"28", x"28", x"00", x"23", 30);
    period("tape 600 baud",         x"28", x"CC", x"05", x"23", 2 * (16#5CC# + 7));
    period("other divisor $29",     x"28", x"29", x"00", x"23", 2 * (16#29# + 7));
    period("other divisor $0128",   x"28", x"28", x"01", x"23", 2 * (16#128# + 7));
    period("channels not joined",   x"20", x"28", x"00", x"23", 56);
    if errors = 0 then report "TB_SIOSPEED: PASS"; else report "TB_SIOSPEED: FAIL " & integer'image(errors) severity error; end if;
    stop <= true;
    wait;
  end process;
end architecture;
