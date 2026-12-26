-- Stereo sample rate converter: one input sample per clk_i (28.359375 MHz) to exactly 48 kHz.
--
--  1. Third-order CIC, decimation by 128: 221.56 kHz, 18 bits (16 + 2 fraction bits).
--  2. Low-pass FIR evaluated at the exact 48 kHz instant: Kaiser-windowed sinc, 60 taps, pass
--     band to 17 kHz, about 60 dB from 31 kHz (what folds back lands above 17 kHz). The impulse
--     response is stored at 16 points per tap; two adjacent phases are computed and interpolated.
--
-- 48 kHz: 28359375 / 48000 = 75625 / 128 clocks per sample, counted in 1/128 of a clock.
-- 48 samples = 28359.375 clocks = one HDMI clock regeneration interval for N = 6144.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity audio_resampler48 is
  port (
    clk_i      : in  std_logic;
    rst_i      : in  std_logic;
    l_i        : in  std_logic_vector(15 downto 0);  -- signed
    r_i        : in  std_logic_vector(15 downto 0);
    valid_o    : out std_logic;                      -- one clock per 48 kHz sample
    l_o        : out std_logic_vector(15 downto 0);
    r_o        : out std_logic_vector(15 downto 0);
    acr_o      : out std_logic;                      -- one clock every 48 samples
    acr_long_o : out std_logic                       -- valid with acr_o: 1 = CTS 28360, 0 = 28359
  );
end entity audio_resampler48;

architecture rtl of audio_resampler48 is

  ---------------------------------------------------------------- filter table
  constant C_TAPS      : natural := 60;          -- of 64 table rows; the 4 oldest are zero
  constant C_PHASES    : natural := 16;
  constant C_COEF_FRAC : natural := 19;
  type t_coef is array (0 to 64 * C_PHASES - 1) of signed(17 downto 0);

  function bessel_i0 (x : real) return real is
    variable term, total : real := 1.0;
  begin
    for k in 1 to 20 loop
      term  := term * (x / (2.0 * real(k))) * (x / (2.0 * real(k)));
      total := total + term;
    end loop;
    return total;
  end function;

  function make_filter return t_coef is
    constant HALF   : real := real(C_TAPS * C_PHASES / 2);
    constant CUTOFF : real := 24000.0 / (28359375.0 / 128.0);
    constant BETA   : real := 5.65;
    type t_real is array (0 to 64 * C_PHASES - 1) of real;
    variable h      : t_real := (others => 0.0);
    variable u, t, s : real;
    variable result : t_coef := (others => (others => '0'));
  begin
    for j in 1 to C_TAPS * C_PHASES - 1 loop
      u := (real(j) - HALF) / HALF;
      t := (real(j) - HALF) / real(C_PHASES);
      if j = C_TAPS * C_PHASES / 2 then
        s := 2.0 * CUTOFF;
      else
        s := sin(2.0 * MATH_PI * CUTOFF * t) / (MATH_PI * t);
      end if;
      h(j) := s * bessel_i0(BETA * sqrt(1.0 - u * u));
    end loop;
    -- every phase gets exactly unity gain at DC
    for p in 0 to C_PHASES - 1 loop
      s := 0.0;
      for k in 0 to 63 loop s := s + h(k * C_PHASES + p); end loop;
      for k in 0 to 63 loop
        result(k * C_PHASES + p) :=
          to_signed(integer(round(h(k * C_PHASES + p) / s * 2.0 ** C_COEF_FRAC)), 18);
      end loop;
    end loop;
    return result;
  end function;

  signal filter : t_coef := make_filter;        -- never written: block ROM
  attribute rom_style : string;
  attribute rom_style of filter : signal is "block";
  signal coef : signed(17 downto 0) := (others => '0');
  signal coef_a : unsigned(9 downto 0);

  ---------------------------------------------------------------- 48 kHz time base
  signal phase48   : unsigned(16 downto 0) := (others => '0');
  signal tick      : std_logic;
  signal overshoot : unsigned(6 downto 0);
  signal count48   : unsigned(5 downto 0) := (others => '0');
  signal eighths   : unsigned(2 downto 0) := (others => '0');

  ---------------------------------------------------------------- CIC
  constant C_ACC : natural := 16 + 3 * 7;
  subtype t_acc is signed(C_ACC - 1 downto 0);
  signal in_l, in_r                         : signed(15 downto 0) := (others => '0');
  signal sum1_l, sum2_l, sum3_l             : t_acc := (others => '0');
  signal sum1_r, sum2_r, sum3_r             : t_acc := (others => '0');
  attribute use_dsp : string;
  attribute use_dsp of sum1_l, sum2_l, sum3_l, sum1_r, sum2_r, sum3_r : signal is "yes";

  signal slot      : unsigned(6 downto 0) := (others => '0');   -- clock in the CIC period
  type t_ring is array (0 to 5) of t_acc;
  signal ring      : t_ring := (others => (others => '0'));     -- comb delays: L 1-3, R 1-3
  signal comb      : t_acc := (others => '0');
  signal comb_r    : t_acc := (others => '0');
  signal comb_step : unsigned(2 downto 0) := "110";             -- 0..5 busy, 6 idle
  signal low_l     : signed(17 downto 0) := (others => '0');

  ---------------------------------------------------------------- history and FIR
  type t_hist is array (0 to 63) of std_logic_vector(35 downto 0);
  signal hist : t_hist := (others => (others => '0'));
  attribute ram_style : string;
  attribute ram_style of hist : signal is "distributed";
  signal newest    : unsigned(5 downto 0) := (others => '0');   -- index of the latest CIC sample
  signal fir_new   : unsigned(5 downto 0) := (others => '0');
  signal fir_phase : unsigned(3 downto 0) := (others => '0');
  signal fir_frac  : unsigned(9 downto 0) := (others => '0');
  -- 0..15 waiting for the CIC, 16..143 two passes of 64, then idle at 255
  signal fir_step  : unsigned(7 downto 0) := (others => '1');
  signal run, pass2 : std_logic;
  signal tap       : unsigned(5 downto 0);
  signal first_q, last_q : std_logic_vector(1 to 3) := (others => '0');
  signal busy_q    : std_logic_vector(1 to 2) := (others => '0');
  signal pass2_q   : std_logic_vector(1 to 3) := (others => '0');
  signal x_l, x_r  : signed(17 downto 0) := (others => '0');
  signal mul_l, mul_r : signed(35 downto 0) := (others => '0');
  signal acc_l, acc_r : signed(39 downto 0) := (others => '0');

  ---------------------------------------------------------------- interpolation
  subtype t_fine is signed(21 downto 0);                        -- 16 bits + 4 fraction, headroom
  signal lo_l, lo_r, hi_l, hi_r : t_fine := (others => '0');
  signal mix_step  : unsigned(2 downto 0) := (others => '1');
  signal mix_base  : t_fine := (others => '0');
  signal mix_diff  : signed(22 downto 0) := (others => '0');
  signal mix_prod  : signed(33 downto 0) := (others => '0');
  signal mix_sum   : t_fine := (others => '0');

  function to_pcm (v : t_fine) return std_logic_vector is
    variable r : signed(17 downto 0);
  begin
    r := resize(shift_right(v + 8, 4), 18);
    if r > 32767 then return x"7FFF";
    elsif r < -32768 then return x"8000";
    else return std_logic_vector(r(15 downto 0));
    end if;
  end function;

begin

  ---------------------------------------------------------------- 48 kHz time base
  tick      <= '1' when phase48 >= 75625 - 128 else '0';
  overshoot <= resize(phase48 - (75625 - 128), 7);

  process (clk_i)
  begin
    if rising_edge(clk_i) then
      acr_o <= '0';
      if tick = '1' then
        phase48 <= resize(overshoot, 17);
        if count48 = 47 then
          count48 <= (others => '0');
          acr_o   <= '1';
          -- 3 of 8 intervals are one clock longer
          eighths <= eighths + 3;
          if eighths >= 5 then acr_long_o <= '1'; else acr_long_o <= '0'; end if;
        else
          count48 <= count48 + 1;
        end if;
      else
        phase48 <= phase48 + 128;
      end if;
      if rst_i = '1' then
        phase48 <= (others => '0');
        count48 <= (others => '0');
        eighths <= (others => '0');
        acr_o   <= '0';
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- CIC (wraps by design)
  process (clk_i)
    variable d : t_acc;
  begin
    if rising_edge(clk_i) then
      in_l <= signed(l_i);
      in_r <= signed(r_i);
      sum1_l <= sum1_l + in_l;   sum1_r <= sum1_r + in_r;
      sum2_l <= sum2_l + sum1_l; sum2_r <= sum2_r + sum1_r;
      sum3_l <= sum3_l + sum2_l; sum3_r <= sum3_r + sum2_r;

      slot <= slot + 1;
      d := comb - ring(5);
      if comb_step < 6 then
        ring      <= comb & ring(0 to 4);
        comb      <= d;
        comb_step <= comb_step + 1;
        if comb_step = 2 then
          low_l <= d(C_ACC - 1 downto C_ACC - 18);
          comb  <= comb_r;
        elsif comb_step = 5 then
          hist(to_integer(newest)) <= std_logic_vector(low_l) &
                                      std_logic_vector(d(C_ACC - 1 downto C_ACC - 18));
        end if;
      end if;
      if slot = 127 then
        comb      <= sum3_l;
        comb_r    <= sum3_r;
        comb_step <= (others => '0');
        newest    <= newest + 1;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- FIR, oldest sample first
  run   <= '1' when fir_step >= 16 and fir_step < 144 else '0';
  pass2 <= '1' when fir_step >= 80 else '0';
  tap   <= not (fir_step(5 downto 0) - 16);
  coef_a <= (tap & fir_phase) + ("000000000" & pass2);

  process (clk_i)
    variable age  : unsigned(13 downto 0);
    variable pair : std_logic_vector(35 downto 0);
  begin
    if rising_edge(clk_i) then
      if fir_step /= 255 then fir_step <= fir_step + 1; end if;
      if fir_step = 200 then fir_step <= (others => '1'); end if;
      if tick = '1' then
        -- time since the latest CIC sample, in 1/16384 of a CIC period (plus a constant)
        age       := (slot & "1111111") - overshoot;
        fir_phase <= age(13 downto 10);
        fir_frac  <= age(9 downto 0);
        fir_new   <= newest;
        fir_step  <= (others => '0');
      end if;

      if run = '1' then
        coef <= filter(to_integer(coef_a));
        pair := hist(to_integer(fir_new - tap));
        x_l  <= signed(pair(35 downto 18));
        x_r  <= signed(pair(17 downto 0));
      end if;

      first_q <= '0' & first_q(1 to 2);
      last_q  <= '0' & last_q(1 to 2);
      pass2_q <= pass2 & pass2_q(1 to 2);
      if run = '1' and tap = 63 then first_q(1) <= '1'; end if;
      if run = '1' and tap = 0  then last_q(1)  <= '1'; end if;

      busy_q <= run & busy_q(1);
      if busy_q(1) = '1' then             -- clock enables: power, and simulation speed
        mul_l <= x_l * coef;
        mul_r <= x_r * coef;
      end if;
      if busy_q(2) = '1' then
        if first_q(2) = '1' then
          acc_l <= resize(mul_l, 40);
          acc_r <= resize(mul_r, 40);
        else
          acc_l <= acc_l + mul_l;
          acc_r <= acc_r + mul_r;
        end if;
      end if;
      if last_q(3) = '1' then
        if pass2_q(3) = '0' then
          lo_l <= acc_l(C_COEF_FRAC + 19 downto C_COEF_FRAC - 2);
          lo_r <= acc_r(C_COEF_FRAC + 19 downto C_COEF_FRAC - 2);
        else
          hi_l <= acc_l(C_COEF_FRAC + 19 downto C_COEF_FRAC - 2);
          hi_r <= acc_r(C_COEF_FRAC + 19 downto C_COEF_FRAC - 2);
        end if;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- interpolate, one multiplier
  process (clk_i)
  begin
    if rising_edge(clk_i) then
      valid_o <= '0';
      if mix_step /= 7 then mix_step <= mix_step + 1; end if;
      if last_q(3) = '1' and pass2_q(3) = '1' then mix_step <= (others => '0'); end if;

      if mix_step = 0 then
        mix_base <= lo_l;
        mix_diff <= resize(hi_l, 23) - lo_l;
      elsif mix_step = 3 then
        mix_base <= lo_r;
        mix_diff <= resize(hi_r, 23) - lo_r;
      end if;
      if mix_step /= 7 then
        mix_prod <= mix_diff * signed('0' & fir_frac);
      end if;
      mix_sum  <= mix_base + resize(shift_right(mix_prod, 10), 22);
      if mix_step = 3 then
        l_o <= to_pcm(mix_sum);
      elsif mix_step = 6 then
        r_o     <= to_pcm(mix_sum);
        valid_o <= '1';
      end if;
      if rst_i = '1' then
        mix_step <= (others => '1');
        valid_o  <= '0';
      end if;
    end if;
  end process;

end architecture rtl;
