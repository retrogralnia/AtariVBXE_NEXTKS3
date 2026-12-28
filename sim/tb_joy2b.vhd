-- tb_joy2b: extra fire buttons as a program sees them: map_pad -> joy2b_lines -> POKEY.
-- Checks POT values, ALLPOT, both scan speeds and the detection of Joy2B+ (any value but 228 seen).
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity tb_joy2b is
end entity;

architecture sim of tb_joy2b is
  signal clk, rst_n, en179, wr : std_logic := '0';
  signal stop  : boolean := false;
  signal addr  : std_logic_vector(3 downto 0) := x"0";
  signal din, dout : std_logic_vector(7 downto 0) := x"00";
  signal pot_in : std_logic_vector(7 downto 0) := x"00";
  signal ext1, ext2 : std_logic_vector(3 downto 0) := "0000";
  signal mode  : std_logic_vector(1 downto 0) := "00";
  signal seen, menu : std_logic := '0';
begin
  clk <= not clk after 5 ns when not stop;

  process (clk)
    variable n : natural := 0;
  begin
    if rising_edge(clk) then
      en179 <= '0';
      n := (n + 1) mod 4;
      if n = 0 then en179 <= '1'; end if;
    end if;
  end process;

  pot_in(3 downto 0) <= joy2b_lines(map_pad("00000", ext1, mode, '0', seen),
                                    map_pad("00000", ext2, mode, '0', '0'), menu);

  dut : entity work.pokey
    port map (CLK => clk, ENABLE_179 => en179, ADDR => addr, DATA_IN => din, WR_EN => wr,
              RESET_N => rst_n, keyboard_response => "11", POT_IN => pot_in, SIO_IN1 => '1', DATA_OUT => dout);

  process
    variable errors : natural := 0;
    variable fast   : boolean;
    type t_vals is array (0 to 3) of natural;
    variable v, prev : t_vals;
    variable exists_v, clicked : std_logic_vector(3 downto 0);

    procedure poke(a : std_logic_vector(3 downto 0); d : std_logic_vector(7 downto 0)) is
    begin
      wait until falling_edge(clk);
      addr <= a; din <= d; wr <= '1';
      wait until falling_edge(clk);
      wr <= '0';
    end procedure;

    procedure peek(a : natural; r : out natural) is
    begin
      wait until falling_edge(clk);
      addr <= std_logic_vector(to_unsigned(a, 4));
      wait until falling_edge(clk);
      wait until falling_edge(clk);
      r := to_integer(unsigned(dout));
    end procedure;

    -- one frame: start the scan, wait, read; then what test programs do with the values
    procedure frame(want : t_vals; what : string) is
      variable all_mid, all_end, w : natural;
    begin
      poke(x"B", x"00");
      if fast then wait for 100 * 40 ns; else wait for 100 * 114 * 40 ns; end if;
      peek(8, all_mid);
      if fast then wait for 150 * 40 ns; else wait for 140 * 114 * 40 ns; end if;
      peek(8, all_end);
      w := 240;                                             -- ports 3 and 4: open
      for i in 0 to 3 loop
        peek(i, v(i));
        if want(i) = 228 then w := w + 2**i; end if;
        if v(i) /= want(i) then
          errors := errors + 1;
          report what & ": POT" & integer'image(i) & " = " & integer'image(v(i)) &
                 ", expected " & integer'image(want(i)) severity warning;
        end if;
        clicked(i) := '0';
        if v(i) /= 228 then exists_v(i) := '1'; end if;
        if v(i) /= prev(i) and v(i) = 228 then clicked(i) := '1'; end if;
        prev(i) := v(i);
      end loop;
      if all_mid /= w or all_end /= 0 then
        errors := errors + 1;
        report what & ": ALLPOT " & integer'image(all_mid) & ", " & integer'image(all_end) severity warning;
      end if;
    end procedure;

    procedure chk(got, want : std_logic_vector(3 downto 0); what : string) is
    begin
      if got /= want then errors := errors + 1; report what severity warning; end if;
    end procedure;

    procedure new_program is
    begin
      exists_v := "0000"; prev := (others => 228);
    end procedure;
  begin
    for speed in 0 to 1 loop
      fast := speed = 1;
      rst_n <= '0'; seen <= '0'; ext1 <= "0000"; ext2 <= "0000"; mode <= "10";
      wait for 200 ns;
      rst_n <= '1';
      if fast then poke(x"F", x"07"); else poke(x"F", x"03"); end if;
      wait for 20 us;

      -- plain joysticks: nothing found in any mode
      new_program;
      for m in 0 to 3 loop
        mode <= std_logic_vector(to_unsigned(m, 2));
        frame((228, 228, 228, 228), "plain joystick");
      end loop;
      chk(exists_v, "0000", "plain joystick must not be detected");

      -- pads in both ports, A=F3 C=F2
      new_program;
      mode <= "10"; ext1 <= "1000"; ext2 <= "1000";
      frame((1, 1, 1, 1), "F3/F2 released");
      chk(exists_v, "1111", "F3/F2: buttons 2 and 3 detected in both ports");
      chk(clicked, "0000", "F3/F2: no click after start");
      ext1 <= "1010"; frame((228, 1, 1, 1), "C of pad 1");   chk(clicked, "0001", "click C of pad 1");
      ext1 <= "1010"; frame((228, 1, 1, 1), "C held");       chk(clicked, "0000", "held is one click");
      ext1 <= "1001"; frame((1, 228, 1, 1), "A of pad 1");   chk(clicked, "0010", "click A of pad 1");
      ext1 <= "1000"; ext2 <= "1011";
      frame((1, 1, 228, 228), "A and C of pad 2");           chk(clicked, "1100", "click A and C of pad 2");
      menu <= '1'; frame((1, 1, 1, 1), "menu open"); menu <= '0';
      ext2 <= "1000"; frame((1, 1, 1, 1), "released again");

      -- only one extra button in the modes with up on a button
      for m in 0 to 1 loop
        if m = 0 then mode <= "01"; else mode <= "11"; end if;
        ext1 <= "1000";
        wait for 1 us;
        new_program;
        frame((1, 228, 1, 228), "up mode released");
        chk(exists_v, "0101", "up mode: only button 2 detected");
        if m = 0 then ext1 <= "1010"; else ext1 <= "1001"; end if;
        frame((228, 228, 1, 228), "up mode fire 2");         chk(clicked, "0001", "up mode: click");
        if m = 0 then ext1 <= "1001"; else ext1 <= "1010"; end if;
        frame((1, 228, 1, 228), "up mode, up button");
      end loop;

      -- STANDARD: a pad is a plain joystick
      mode <= "00"; ext1 <= "1011";
      wait for 1 us;
      new_program;
      frame((228, 228, 228, 228), "STANDARD");
      chk(exists_v, "0000", "STANDARD: nothing detected");

      -- joystick with a button on pin 9, after its first press
      mode <= "01"; ext1 <= "0010"; ext2 <= "0000"; seen <= '1';
      frame((228, 228, 228, 228), "pin 9 pressed");
      ext1 <= "0000"; frame((1, 228, 228, 228), "pin 9 released");
      chk(exists_v, "0001", "pin 9 button detected");
      ext1 <= "0010"; frame((228, 228, 228, 228), "pin 9 pressed again");
      chk(clicked, "0001", "pin 9 click");
    end loop;

    if errors = 0 then report "TB_JOY2B: PASS";
    else report "TB_JOY2B: FAIL " & integer'image(errors) severity error; end if;
    stop <= true;
    wait;
  end process;
end architecture;
