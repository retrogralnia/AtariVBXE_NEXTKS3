-- Testbench mdpad_scan: Sega Mega Drive pads (3 and 6 button) and a plain joystick on the
-- two connectors of the Next (shared inputs via joysel, shared select line pin 7).
-- Times scaled: phase 8 clocks, cycle 256 clocks; the 6-button pad resets its select
-- counter after 160 clocks without a select edge (real pad ~1.5 ms vs 2.3 ms cycle).
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity tb_mdpad is
end entity;

architecture sim of tb_mdpad is
  constant T_RESET : natural := 160;
  signal clk : std_logic := '0';
  signal p1, p2, p3, p4, p6, p9, sel, p7 : std_logic;
  signal joy_l, joy_r : t_joy;
  signal ext_l, ext_r : std_logic_vector(3 downto 0);
  -- buttons: 0 up 1 down 2 left 3 right 4 A 5 B 6 C 7 START 8 X 9 Y 10 Z 11 MODE
  signal bl, br : std_logic_vector(11 downto 0) := (others => '0');
  signal kind_l : natural := 6;      -- 6 = 6-button pad, 3 = 3-button pad, 0 = plain joystick
  signal kind_r : natural := 0;
  signal pl, pr : std_logic_vector(5 downto 0);   -- 9 6 4 3 2 1 of each pad
  signal cnt_l, cnt_r : natural := 0;              -- select low pulses since the reset
  signal idle_l, idle_r : natural := 0;
  signal p7_prev : std_logic := '1';
  signal min_gap, gap : natural := 0;
  signal npulse : natural := 0;
  signal errors : natural := 0;
  signal done : boolean := false;

  function pad(kind : natural; b : std_logic_vector(11 downto 0); s : std_logic; n : natural)
    return std_logic_vector is                     -- returns 9 6 4 3 2 1 (active low)
    variable r : std_logic_vector(5 downto 0);
  begin
    if kind = 0 then
      r := not (b(6) & b(5) & b(3) & b(2) & b(1) & b(0));     -- pin 9 = 2nd button
    elsif s = '1' then
      if kind = 6 and n >= 3 then
        r := not (b(6) & b(5) & b(11) & b(8) & b(9) & b(10)); -- X Y Z MODE on 1-4
      else
        r := not (b(6) & b(5) & b(3) & b(2) & b(1) & b(0));
      end if;
    else
      if kind = 6 and n = 3 then
        r := not (b(7) & b(4)) & "0000";
      else
        r := not (b(7) & b(4)) & "00" & not (b(1) & b(0));
      end if;
    end if;
    return r;
  end function;
begin
  clk <= not clk after 5 ns when not done;

  dut : entity work.mdpad_scan
    generic map (PHASE_BITS => 3, CYCLE_BITS => 8)
    port map (clk_i => clk, joyp1_i => p1, joyp2_i => p2, joyp3_i => p3, joyp4_i => p4,
              joyp6_i => p6, joyp9_i => p9, joysel_o => sel, joyp7_o => p7,
              joy_l_o => joy_l, joy_r_o => joy_r, ext_l_o => ext_l, ext_r_o => ext_r);

  -- pads: select counter (falling edges of pin 7), reset after T_RESET clocks without edges
  process (clk)
  begin
    if rising_edge(clk) then
      p7_prev <= p7;
      if p7 /= p7_prev then
        idle_l <= 0;
        if p7 = '0' then
          cnt_l <= cnt_l + 1;
          npulse <= npulse + 1;
          if npulse > 0 and (min_gap = 0 or gap < min_gap) then min_gap <= gap; end if;
          gap <= 0;
        end if;
      else
        gap <= gap + 1;
        if idle_l >= T_RESET then cnt_l <= 0; else idle_l <= idle_l + 1; end if;
      end if;
    end if;
  end process;
  cnt_r <= cnt_l;                   -- pin 7 is shared: both pads count the same pulses

  pl <= pad(kind_l, bl, p7, cnt_l);
  pr <= pad(kind_r, br, p7, cnt_r);
  (p9, p6, p4, p3, p2, p1) <= pr when sel = '1' else pl;

  process
    procedure wait_cycles(n : natural) is
    begin
      for i in 1 to n * 256 loop
        wait until rising_edge(clk);
      end loop;
    end procedure;
    procedure chk(c : boolean; msg : string) is
    begin
      if c then
        report "ok   " & msg;
      else
        report "FAIL " & msg severity error;
        errors <= errors + 1;
      end if;
    end procedure;
  begin
    wait_cycles(3);
    chk(joy_l = "00000" and ext_l = "1000", "6-button pad left, nothing pressed: MD detected");
    chk(joy_r = "00000" and ext_r = "0000", "plain joystick right, nothing pressed: no MD");

    bl <= "000011110001";             -- up, A, B, C, START
    br <= "000001100100";             -- left, fire, 2nd button
    wait_cycles(3);
    chk(joy_l = "10001", "pad: up + B (fire)");
    chk(ext_l = "1111", "pad: A, C, START, MD");
    chk(joy_r = "10100", "joystick: left + fire");
    chk(ext_r = "0010", "joystick: 2nd button (pin 9) = C, no A / START");

    bl <= "111100001010";             -- down, right, X Y Z MODE (must not disturb)
    wait_cycles(3);
    chk(joy_l = "01010" and ext_l = "1000", "6-button pad: X Y Z MODE ignored, down + right");

    kind_r <= 3;
    br <= "000010011000";             -- right, A, START
    wait_cycles(3);
    chk(ext_r = "1101" and joy_r = "01000", "3-button pad right: A, START, MD, right");
    br <= "000000000000";
    bl <= "000000000000";
    wait_cycles(3);
    chk(ext_l = "1000" and ext_r = "1000" and joy_l = "00000" and joy_r = "00000", "both pads released");

    chk(min_gap > T_RESET, "select low pulses " & integer'image(min_gap) & " clocks apart (> reset time)");
    chk(npulse >= 14 and npulse <= 16, "one select pulse per cycle (" & integer'image(npulse) & ")");

    if errors = 0 then
      report "TB_MDPAD: PASS";
    else
      report "TB_MDPAD: FAIL" severity failure;
    end if;
    done <= true;
    wait;
  end process;
end architecture;
