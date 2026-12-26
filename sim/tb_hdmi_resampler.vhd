-- Test of audio_resampler48: pass band gain, rejection of tones that would fold into the audible
-- range, exact output rate, and full-scale square wave without overflow.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity tb_hdmi_resampler is
end entity;

architecture sim of tb_hdmi_resampler is
  signal clk   : std_logic := '0';
  signal rst   : std_logic := '1';
  signal done  : boolean := false;
  signal l, r, ol, orr : std_logic_vector(15 downto 0) := (others => '0');
  signal valid, acr, acr_long : std_logic;
  signal f_l, f_r, a_l, a_r : real := 0.0;
  signal square : boolean := false;
begin
  clk <= not clk after 5 ns when not done;
  rst <= '0' after 100 ns;
  dut : entity work.audio_resampler48
    port map (clk_i => clk, rst_i => rst, l_i => l, r_i => r, valid_o => valid, l_o => ol, r_o => orr,
              acr_o => acr, acr_long_o => acr_long);

  process (clk)
    variable n : natural := 0;
    variable p : real;
  begin
    if rising_edge(clk) then
      n := n + 1;
      if n mod 16 = 0 then                -- 1.77 MHz steps
        p := real(n) / 28359375.0 * MATH_2_PI;
        if square then
          if sin(p * f_l) >= 0.0 then l <= x"7FFF"; else l <= x"8000"; end if;
          r <= x"8000";
        else
          l <= std_logic_vector(to_signed(integer(a_l * sin(p * f_l)), 16));
          r <= std_logic_vector(to_signed(integer(a_r * sin(p * f_r)), 16));
        end if;
      end if;
    end if;
  end process;

  process
    variable at, n48 : natural := 0;
    type t_res is record rms, peak : real; end record;
    variable rl, rr : t_res;
    procedure measure (count : natural) is
      variable v : real;
    begin
      rl := (0.0, 0.0); rr := (0.0, 0.0);
      for i in 1 to 80 loop wait until rising_edge(clk) and valid = '1'; end loop;
      for i in 1 to count loop
        wait until rising_edge(clk) and valid = '1';
        v := real(to_integer(signed(ol)));  rl.rms := rl.rms + v * v; rl.peak := realmax(rl.peak, abs v);
        v := real(to_integer(signed(orr))); rr.rms := rr.rms + v * v; rr.peak := realmax(rr.peak, abs v);
      end loop;
      rl.rms := sqrt(rl.rms / real(count)); rr.rms := sqrt(rr.rms / real(count));
    end procedure;
    procedure tone (fl, fr, lo, hi : real) is      -- gain limits in dB for both channels
      variable gl, gr : real;
    begin
      f_l <= fl; f_r <= fr; a_l <= 32000.0; a_r <= 32000.0;
      measure(960);
      gl := 20.0 * log10((rl.rms + 0.001) * sqrt(2.0) / 32000.0);
      gr := 20.0 * log10((rr.rms + 0.001) * sqrt(2.0) / 32000.0);
      report integer'image(integer(fl)) & " Hz: " & integer'image(integer(100.0 * gl)) & "   " &
             integer'image(integer(fr)) & " Hz: " & integer'image(integer(100.0 * gr)) & "  (dB x 100)";
      assert gl >= lo and gl <= hi and gr >= lo and gr <= hi report "gain" severity failure;
    end procedure;
  begin
    tone(1000.0, 5000.0, -0.05, 0.05);
    tone(10000.0, 15000.0, -0.5, 0.05);
    tone(33000.0, 38000.0, -200.0, -50.0);
    tone(47000.0, 49000.0, -200.0, -55.0);
    tone(95000.0, 143000.0, -200.0, -55.0);
    tone(220557.0, 222557.0, -200.0, -55.0);
    tone(442000.0, 880000.0, -200.0, -55.0);
    -- full scale: clipping, never wrapping
    square <= true; f_l <= 100.0;
    for i in 1 to 100 loop wait until rising_edge(clk) and valid = '1'; end loop;
    n48 := 0;
    for i in 1 to 2000 loop
      wait until rising_edge(clk) and valid = '1';
      assert orr = x"8000" report "DC full scale" severity failure;
      if abs (to_integer(signed(ol))) > 32000 then n48 := n48 + 1; end if;
    end loop;
    report "full-scale square: " & integer'image(n48) & " of 2000 samples near the rails";
    assert n48 > 1850 report "square wave" severity failure;
    report "TB_HDMI_RESAMPLER: PASS";
    done <= true;
    wait;
  end process;

  -- exactly 128 samples in 75625 clocks, 48 samples per ACR event
  process (clk)
    variable n, s, since : natural := 0;
    variable t0 : integer := -1;
    variable since_acr : integer := -1;
  begin
    if rising_edge(clk) then
      n := n + 1;
      if valid = '1' then
        if t0 < 0 then t0 := n; else s := s + 1; end if;
        if s mod 128 = 0 then
          assert abs (n - t0 - s / 128 * 75625) <= 1 report "output rate" severity failure;
        end if;
      end if;
      if since_acr >= 0 then since_acr := since_acr + 1; end if;
      if acr = '1' then
        assert since_acr < 0 or since_acr = 28359 or since_acr = 28360 report "ACR interval" severity failure;
        since_acr := 0;
      end if;
    end if;
  end process;
end architecture;
