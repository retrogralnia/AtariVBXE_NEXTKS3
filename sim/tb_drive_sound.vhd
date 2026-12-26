-- tb_drive_sound: level off = unchanged sound, one kick per head step, shortest buzz, silence
-- without a head step, low quieter than high, saturation, pause. Writes the samples to build/drive_sound.txt
-- (python sim/mk_drive_wav.py makes a WAV file of them).
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

entity tb_drive_sound is
end entity;

architecture sim of tb_drive_sound is
  constant C_TICK : positive := 4;
  signal clk, rst, pause, wr, done : std_logic := '0';
  signal level : std_logic_vector(1 downto 0) := "10";
  signal steps : std_logic_vector(7 downto 0) := (others => '0');
  signal l_i, l_o, r_o : std_logic_vector(15 downto 0) := (others => '0');
begin
  clk <= not clk after 5 ns when done = '0' else '0';

  dut : entity work.drive_sound
    generic map (G_TICK => C_TICK)
    port map (clk_i => clk, rst_i => rst, pause_i => pause, level_i => level, wr_i => wr,
              steps_i => steps, l_i => l_i, r_i => l_i, l_o => l_o, r_o => r_o);

  process
    file f : text open write_mode is "build/drive_sound.txt";
    variable ln : line;
    variable errors, kicks, peak, hi, lo, first, total, n : integer := 0;

    procedure check(ok : boolean; what : string) is
    begin
      if ok then report "ok   " & what;
      else report "FAIL " & what severity error; errors := errors + 1; end if;
    end procedure;
    procedure access_disk(count : natural) is
    begin
      steps <= std_logic_vector(to_unsigned(count, 8)); wr <= '1';
      wait until rising_edge(clk); wr <= '0';
    end procedure;
    -- n samples: file, peak, kicks (the resonator jumps by more than 5000 only then)
    procedure run(samples : natural; save : boolean := true) is
      variable v, bnd, last : integer;
    begin
      peak := 0; kicks := 0;
      last := to_integer(<<signal dut.band : signed(17 downto 0)>>);
      for i in 1 to samples loop
        for k in 1 to C_TICK loop wait until rising_edge(clk); end loop;
        v := to_integer(signed(l_o));
        bnd := to_integer(<<signal dut.band : signed(17 downto 0)>>);
        if bnd - last > 5000 then kicks := kicks + 1; end if;
        last := bnd;
        if abs v > peak then peak := abs v; end if;
        if save then write(ln, v); writeline(f, ln); end if;
      end loop;
    end procedure;
  begin
    rst <= '1'; wait until rising_edge(clk); wait until rising_edge(clk); rst <= '0';
    run(480);
    check(peak = 0, "silent before the first access");
    access_disk(1);  run(14400); check(kicks = 14, "1 track: shortest buzz, found " & integer'image(kicks)); hi := peak;
    access_disk(17); run(14400); check(kicks = 17, "17 tracks: 17 steps, found " & integer'image(kicks));
    access_disk(127); run(24000); check(kicks = 40, "127: limited to 40 steps, found " & integer'image(kicks));
    check(peak < 32767, "no overflow");
    access_disk(15); access_disk(16); run(9600); check(kicks = 31, "two seeks in a row add up");
    -- normal loading: a sector every 70 ms, next track every 18 sectors
    for i in 1 to 72 loop
      if i mod 18 = 0 then access_disk(1); else access_disk(0); end if;
      run(3360);
      total := total + kicks;
    end loop;
    n := 4 * 14;
    check(total = n, "loading: " & integer'image(total) & " kicks, expected " & integer'image(n));
    access_disk(128 + 24); run(14400);
    check(kicks = 24 + 3, "back to track 0: 24 steps and 3 knocks, found " & integer'image(kicks));
    check(peak < 32767, "knocks: no overflow, peak " & integer'image(peak));
    access_disk(128 + 1); run(1000); access_disk(5); run(14400);
    check(kicks <= 28, "head leaves track 0 before the knocks: none of them, found " & integer'image(kicks));
    access_disk(0); run(4800); check(kicks = 0 and peak <= 8, "same track: silent");
    run(4800);   check(peak <= 8, "silent afterwards, no background noise, peak " & integer'image(peak));

    level <= "01"; access_disk(1); run(9600); lo := peak;
    check(lo > 100 and lo * 3 < hi, "LOW quieter");

    level <= "10"; access_disk(20); run(1000, false);
    pause <= '1'; run(4, false); first := to_integer(signed(l_o)); run(4800, false);
    check(kicks = 0 and to_integer(signed(l_o)) = first, "pause: frozen");
    pause <= '0'; run(9600, false);
    check(kicks = 16, "after the pause: the other steps, found " & integer'image(kicks));

    l_i <= x"7FF0"; access_disk(5); run(4800, false);
    first := 0;
    access_disk(5);
    for i in 1 to 6000 loop
      wait until rising_edge(clk);
      if signed(l_o) < 0 then first := first + 1; end if;
    end loop;
    check(first = 0, "loud sound: saturated, no wrap");
    level <= "00"; access_disk(40); l_i <= x"1234"; run(3, false); first := 0;
    for i in 1 to 20000 loop
      wait until rising_edge(clk);
      if l_o /= x"1234" or r_o /= x"1234" then first := first + 1; end if;
    end loop;
    check(first = 0, "OFF: sound passes unchanged");
    level <= "10"; l_i <= x"0000"; access_disk(10); run(500, false);
    rst <= '1'; wait until rising_edge(clk); rst <= '0'; run(3, false); run(4800, false);
    check(peak = 0, "cold start: silent");

    if errors = 0 then report "TB_DRIVE_SOUND: PASS"; else report "TB_DRIVE_SOUND: FAIL" severity error; end if;
    done <= '1';
    wait;
  end process;
end architecture;
