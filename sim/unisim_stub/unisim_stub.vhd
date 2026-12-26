-- Behavioural stand-ins for the few 7-series primitives used by the project.
-- Simulation only (compile into library "unisim"); Vivado uses its own library.
-- Generic and port names follow UG953 / UG471 / UG470.
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- Limits:
--   * no propagation delays: every cell costs exactly one delta cycle, so clocks
--     that pass through the same number of BUFGs stay aligned
--   * MMCME2_BASE: an output with CLKOUTn_DIVIDE = 1 (the default) is treated as
--     unused and stays low; nobody can use the raw VCO frequency on a BUFG and
--     the events would only slow the simulation down
--   * OSERDESE2: serial latency is constant, but not claimed to equal silicon

library ieee;
use ieee.std_logic_1164.all;

package vcomponents is

  component BUFG
    port (
      O : out std_ulogic;
      I : in  std_ulogic
    );
  end component;

  component MMCME2_BASE
    generic (
      BANDWIDTH          : string  := "OPTIMIZED";
      CLKFBOUT_MULT_F    : real    := 5.000;
      CLKFBOUT_PHASE     : real    := 0.000;
      CLKIN1_PERIOD      : real    := 0.000;
      CLKOUT0_DIVIDE_F   : real    := 1.000;
      CLKOUT0_DUTY_CYCLE : real    := 0.500;
      CLKOUT0_PHASE      : real    := 0.000;
      CLKOUT1_DIVIDE     : integer := 1;
      CLKOUT1_DUTY_CYCLE : real    := 0.500;
      CLKOUT1_PHASE      : real    := 0.000;
      CLKOUT2_DIVIDE     : integer := 1;
      CLKOUT2_DUTY_CYCLE : real    := 0.500;
      CLKOUT2_PHASE      : real    := 0.000;
      CLKOUT3_DIVIDE     : integer := 1;
      CLKOUT3_DUTY_CYCLE : real    := 0.500;
      CLKOUT3_PHASE      : real    := 0.000;
      CLKOUT4_CASCADE    : boolean := false;
      CLKOUT4_DIVIDE     : integer := 1;
      CLKOUT4_DUTY_CYCLE : real    := 0.500;
      CLKOUT4_PHASE      : real    := 0.000;
      CLKOUT5_DIVIDE     : integer := 1;
      CLKOUT5_DUTY_CYCLE : real    := 0.500;
      CLKOUT5_PHASE      : real    := 0.000;
      CLKOUT6_DIVIDE     : integer := 1;
      CLKOUT6_DUTY_CYCLE : real    := 0.500;
      CLKOUT6_PHASE      : real    := 0.000;
      DIVCLK_DIVIDE      : integer := 1;
      REF_JITTER1        : real    := 0.010;
      STARTUP_WAIT       : boolean := false
    );
    port (
      CLKFBOUT  : out std_ulogic;
      CLKFBOUTB : out std_ulogic;
      CLKOUT0   : out std_ulogic;
      CLKOUT0B  : out std_ulogic;
      CLKOUT1   : out std_ulogic;
      CLKOUT1B  : out std_ulogic;
      CLKOUT2   : out std_ulogic;
      CLKOUT2B  : out std_ulogic;
      CLKOUT3   : out std_ulogic;
      CLKOUT3B  : out std_ulogic;
      CLKOUT4   : out std_ulogic;
      CLKOUT5   : out std_ulogic;
      CLKOUT6   : out std_ulogic;
      LOCKED    : out std_ulogic;
      CLKFBIN   : in  std_ulogic;
      CLKIN1    : in  std_ulogic;
      PWRDWN    : in  std_ulogic;
      RST       : in  std_ulogic
    );
  end component;

  component ODDR
    generic (
      DDR_CLK_EDGE   : string := "OPPOSITE_EDGE";
      INIT           : bit    := '0';
      IS_C_INVERTED  : bit    := '0';
      IS_D1_INVERTED : bit    := '0';
      IS_D2_INVERTED : bit    := '0';
      SRTYPE         : string := "SYNC"
    );
    port (
      Q  : out std_ulogic;
      C  : in  std_ulogic;
      CE : in  std_ulogic;
      D1 : in  std_ulogic;
      D2 : in  std_ulogic;
      R  : in  std_ulogic := 'L';
      S  : in  std_ulogic := 'L'
    );
  end component;

  component IOBUF
    generic (
      DRIVE        : integer := 12;
      IBUF_LOW_PWR : boolean := true;
      IOSTANDARD   : string  := "DEFAULT";
      SLEW         : string  := "SLOW"
    );
    port (
      O  : out   std_ulogic;
      IO : inout std_logic;
      I  : in    std_ulogic;
      T  : in    std_ulogic
    );
  end component;

  component OBUFDS
    generic (
      IOSTANDARD : string := "DEFAULT";
      SLEW       : string := "SLOW"
    );
    port (
      O  : out std_ulogic;
      OB : out std_ulogic;
      I  : in  std_ulogic
    );
  end component;

  component OSERDESE2
    generic (
      DATA_RATE_OQ       : string  := "DDR";
      DATA_RATE_TQ       : string  := "DDR";
      DATA_WIDTH         : integer := 4;
      INIT_OQ            : bit     := '0';
      INIT_TQ            : bit     := '0';
      IS_CLKDIV_INVERTED : bit     := '0';
      IS_CLK_INVERTED    : bit     := '0';
      IS_D1_INVERTED     : bit     := '0';
      IS_D2_INVERTED     : bit     := '0';
      IS_D3_INVERTED     : bit     := '0';
      IS_D4_INVERTED     : bit     := '0';
      IS_D5_INVERTED     : bit     := '0';
      IS_D6_INVERTED     : bit     := '0';
      IS_D7_INVERTED     : bit     := '0';
      IS_D8_INVERTED     : bit     := '0';
      IS_T1_INVERTED     : bit     := '0';
      IS_T2_INVERTED     : bit     := '0';
      IS_T3_INVERTED     : bit     := '0';
      IS_T4_INVERTED     : bit     := '0';
      SERDES_MODE        : string  := "MASTER";
      SRVAL_OQ           : bit     := '0';
      SRVAL_TQ           : bit     := '0';
      TBYTE_CTL          : string  := "FALSE";
      TBYTE_SRC          : string  := "FALSE";
      TRISTATE_WIDTH     : integer := 4
    );
    port (
      OFB       : out std_ulogic;
      OQ        : out std_ulogic;
      SHIFTOUT1 : out std_ulogic;
      SHIFTOUT2 : out std_ulogic;
      TBYTEOUT  : out std_ulogic;
      TFB       : out std_ulogic;
      TQ        : out std_ulogic;
      CLK       : in  std_ulogic;
      CLKDIV    : in  std_ulogic;
      D1        : in  std_ulogic;
      D2        : in  std_ulogic;
      D3        : in  std_ulogic;
      D4        : in  std_ulogic;
      D5        : in  std_ulogic;
      D6        : in  std_ulogic;
      D7        : in  std_ulogic;
      D8        : in  std_ulogic;
      OCE       : in  std_ulogic;
      RST       : in  std_ulogic;
      SHIFTIN1  : in  std_ulogic;
      SHIFTIN2  : in  std_ulogic;
      T1        : in  std_ulogic;
      T2        : in  std_ulogic;
      T3        : in  std_ulogic;
      T4        : in  std_ulogic;
      TBYTEIN   : in  std_ulogic;
      TCE       : in  std_ulogic
    );
  end component;

  component ICAPE2
    generic (
      DEVICE_ID         : bit_vector := X"03651093";
      ICAP_WIDTH        : string     := "X32";
      SIM_CFG_FILE_NAME : string     := "NONE"
    );
    port (
      O     : out std_logic_vector(31 downto 0);
      CLK   : in  std_ulogic;
      CSIB  : in  std_ulogic;
      I     : in  std_logic_vector(31 downto 0);
      RDWRB : in  std_ulogic
    );
  end component;

end package;

-- ---------------------------------------------------------------- BUFG
library ieee;
use ieee.std_logic_1164.all;

entity BUFG is
  port (
    O : out std_ulogic;
    I : in  std_ulogic
  );
end entity;

architecture stub of BUFG is
begin
  O <= I;
end architecture;

-- ---------------------------------------------------------------- MMCME2_BASE
library ieee;
use ieee.std_logic_1164.all;
use ieee.math_real.all;

entity MMCME2_BASE is
  generic (
    BANDWIDTH          : string  := "OPTIMIZED";
    CLKFBOUT_MULT_F    : real    := 5.000;
    CLKFBOUT_PHASE     : real    := 0.000;
    CLKIN1_PERIOD      : real    := 0.000;
    CLKOUT0_DIVIDE_F   : real    := 1.000;
    CLKOUT0_DUTY_CYCLE : real    := 0.500;
    CLKOUT0_PHASE      : real    := 0.000;
    CLKOUT1_DIVIDE     : integer := 1;
    CLKOUT1_DUTY_CYCLE : real    := 0.500;
    CLKOUT1_PHASE      : real    := 0.000;
    CLKOUT2_DIVIDE     : integer := 1;
    CLKOUT2_DUTY_CYCLE : real    := 0.500;
    CLKOUT2_PHASE      : real    := 0.000;
    CLKOUT3_DIVIDE     : integer := 1;
    CLKOUT3_DUTY_CYCLE : real    := 0.500;
    CLKOUT3_PHASE      : real    := 0.000;
    CLKOUT4_CASCADE    : boolean := false;
    CLKOUT4_DIVIDE     : integer := 1;
    CLKOUT4_DUTY_CYCLE : real    := 0.500;
    CLKOUT4_PHASE      : real    := 0.000;
    CLKOUT5_DIVIDE     : integer := 1;
    CLKOUT5_DUTY_CYCLE : real    := 0.500;
    CLKOUT5_PHASE      : real    := 0.000;
    CLKOUT6_DIVIDE     : integer := 1;
    CLKOUT6_DUTY_CYCLE : real    := 0.500;
    CLKOUT6_PHASE      : real    := 0.000;
    DIVCLK_DIVIDE      : integer := 1;
    REF_JITTER1        : real    := 0.010;
    STARTUP_WAIT       : boolean := false
  );
  port (
    CLKFBOUT  : out std_ulogic;
    CLKFBOUTB : out std_ulogic;
    CLKOUT0   : out std_ulogic;
    CLKOUT0B  : out std_ulogic;
    CLKOUT1   : out std_ulogic;
    CLKOUT1B  : out std_ulogic;
    CLKOUT2   : out std_ulogic;
    CLKOUT2B  : out std_ulogic;
    CLKOUT3   : out std_ulogic;
    CLKOUT3B  : out std_ulogic;
    CLKOUT4   : out std_ulogic;
    CLKOUT5   : out std_ulogic;
    CLKOUT6   : out std_ulogic;
    LOCKED    : out std_ulogic;
    CLKFBIN   : in  std_ulogic;
    CLKIN1    : in  std_ulogic;
    PWRDWN    : in  std_ulogic;
    RST       : in  std_ulogic
  );
end entity;

architecture stub of MMCME2_BASE is
  -- index 0..6 = CLKOUT0..6, 7 = CLKFBOUT
  type t_reals is array (0 to 7) of real;
  constant C_DIV : t_reals := (
    CLKOUT0_DIVIDE_F, real(CLKOUT1_DIVIDE), real(CLKOUT2_DIVIDE), real(CLKOUT3_DIVIDE),
    real(CLKOUT4_DIVIDE), real(CLKOUT5_DIVIDE), real(CLKOUT6_DIVIDE), CLKFBOUT_MULT_F);
  constant C_PHASE : t_reals := (
    CLKOUT0_PHASE, CLKOUT1_PHASE, CLKOUT2_PHASE, CLKOUT3_PHASE,
    CLKOUT4_PHASE, CLKOUT5_PHASE, CLKOUT6_PHASE, CLKFBOUT_PHASE);
  constant C_DUTY : t_reals := (
    CLKOUT0_DUTY_CYCLE, CLKOUT1_DUTY_CYCLE, CLKOUT2_DUTY_CYCLE, CLKOUT3_DUTY_CYCLE,
    CLKOUT4_DUTY_CYCLE, CLKOUT5_DUTY_CYCLE, CLKOUT6_DUTY_CYCLE, 0.5);

  constant C_LOCK_CYCLES : natural := 50;    -- input clocks from start to LOCKED

  signal run    : boolean := false;
  signal origin : time := 0 ns;              -- a rising input edge = phase 0
  signal vco_fs : real := 1.0e6;             -- VCO period in femtoseconds
  signal ck     : std_ulogic_vector(0 to 7) := (others => '0');
  signal lock_r : std_ulogic := '0';
  signal fb_ok  : boolean := false;

  -- Absolute edge time, so that rounding never accumulates and two outputs whose
  -- edges fall on the same VCO count get exactly the same simulation time.
  function at_count(t0 : time; vco, count : real) return time is
    constant C_SPLIT : real := 1.0e9;
    variable v, hi   : real;
  begin
    v  := round(vco * count);
    hi := floor(v / C_SPLIT);
    return t0 + integer(hi) * 1 us + integer(v - hi * C_SPLIT) * 1 fs;
  end function;
begin

  p_check : process
    variable steps : real;
  begin
    assert CLKFBOUT_MULT_F >= 2.0 and CLKFBOUT_MULT_F <= 64.0
           and CLKFBOUT_MULT_F * 8.0 = round(CLKFBOUT_MULT_F * 8.0)
      report "MMCME2_BASE: illegal CLKFBOUT_MULT_F" severity failure;
    assert CLKOUT0_DIVIDE_F >= 1.0 and CLKOUT0_DIVIDE_F <= 128.0
           and CLKOUT0_DIVIDE_F * 8.0 = round(CLKOUT0_DIVIDE_F * 8.0)
      report "MMCME2_BASE: illegal CLKOUT0_DIVIDE_F" severity failure;
    assert DIVCLK_DIVIDE >= 1 and DIVCLK_DIVIDE <= 106
      report "MMCME2_BASE: illegal DIVCLK_DIVIDE" severity failure;
    assert not CLKOUT4_CASCADE
      report "MMCME2_BASE: CLKOUT4_CASCADE is not modelled" severity failure;
    for k in 0 to 6 loop
      assert C_DIV(k) >= 1.0 and C_DIV(k) <= 128.0
        report "MMCME2_BASE: illegal divider of output " & integer'image(k) severity failure;
      -- phase resolution is 1/8 VCO period
      steps := C_PHASE(k) * C_DIV(k) / 45.0;
      assert abs(steps - round(steps)) < 1.0e-3
        report "MMCME2_BASE: phase of output " & integer'image(k) & " is not a multiple of 45/divide"
        severity warning;
    end loop;
    wait;
  end process;

  -- input period measurement, start, lock
  p_lock : process
    variable t_prev  : time := 0 ns;
    variable t_in    : time;
    variable n       : natural := 0;
    variable vco_mhz : real;
  begin
    wait until rising_edge(CLKIN1) or RST = '1' or PWRDWN = '1';
    if RST = '1' or PWRDWN = '1' then
      run    <= false;
      lock_r <= '0';
      n      := 0;
      if RST = '1' or PWRDWN = '1' then
        wait until RST /= '1' and PWRDWN /= '1';
      end if;
    else
      n := n + 1;
      if n = 3 then
        t_in := now - t_prev;
        assert CLKIN1_PERIOD = 0.0 or abs(real(t_in / 1 fs) - CLKIN1_PERIOD * 1.0e6) < 1.0e4
          report "MMCME2_BASE: CLKIN1 does not match CLKIN1_PERIOD" severity warning;
        vco_mhz := CLKFBOUT_MULT_F * 1.0e9 / (real(t_in / 1 fs) * real(DIVCLK_DIVIDE));
        assert vco_mhz >= 600.0 and vco_mhz <= 1440.0
          report "MMCME2_BASE: VCO outside 600..1440 MHz: " & real'image(vco_mhz) severity error;
        vco_fs <= real(t_in / 1 fs) * real(DIVCLK_DIVIDE) / CLKFBOUT_MULT_F;
        origin <= now;
        run    <= true;
      elsif n = C_LOCK_CYCLES then
        assert fb_ok report "MMCME2_BASE: no clock on CLKFBIN, will not lock" severity warning;
        if fb_ok then lock_r <= '1'; end if;
      end if;
      t_prev := now;
    end if;
  end process;

  p_fb : process
  begin
    wait until rising_edge(CLKFBIN) or not run;
    fb_ok <= run;
    if not run then
      wait until run;
    end if;
  end process;

  g_out : for k in 0 to 7 generate
    g_used : if C_DIV(k) > 1.0 generate
      process
        variable n     : real;
        variable shift : real;
        variable t     : time;
      begin
        ck(k) <= '0';
        if not run then
          wait until run;
        end if;
        shift := C_PHASE(k) * C_DIV(k) / 360.0;          -- in VCO periods
        shift := shift - floor(shift / C_DIV(k)) * C_DIV(k);
        n     := 1.0;                                    -- skip a possible cut first pulse
        while run loop
          t := at_count(origin, vco_fs, n * C_DIV(k) + shift);
          wait until not run for t - now;
          exit when not run;
          ck(k) <= '1';
          t := at_count(origin, vco_fs, (n + C_DUTY(k)) * C_DIV(k) + shift);
          wait until not run for t - now;
          exit when not run;
          ck(k) <= '0';
          n := n + 1.0;
        end loop;
      end process;
    end generate;
  end generate;

  CLKOUT0   <= ck(0);
  CLKOUT0B  <= not ck(0);
  CLKOUT1   <= ck(1);
  CLKOUT1B  <= not ck(1);
  CLKOUT2   <= ck(2);
  CLKOUT2B  <= not ck(2);
  CLKOUT3   <= ck(3);
  CLKOUT3B  <= not ck(3);
  CLKOUT4   <= ck(4);
  CLKOUT5   <= ck(5);
  CLKOUT6   <= ck(6);
  CLKFBOUT  <= ck(7);
  CLKFBOUTB <= not ck(7);
  LOCKED    <= lock_r;
end architecture;

-- ---------------------------------------------------------------- ODDR
library ieee;
use ieee.std_logic_1164.all;

entity ODDR is
  generic (
    DDR_CLK_EDGE   : string := "OPPOSITE_EDGE";
    INIT           : bit    := '0';
    IS_C_INVERTED  : bit    := '0';
    IS_D1_INVERTED : bit    := '0';
    IS_D2_INVERTED : bit    := '0';
    SRTYPE         : string := "SYNC"
  );
  port (
    Q  : out std_ulogic;
    C  : in  std_ulogic;
    CE : in  std_ulogic;
    D1 : in  std_ulogic;
    D2 : in  std_ulogic;
    R  : in  std_ulogic := 'L';
    S  : in  std_ulogic := 'L'
  );
end entity;

architecture stub of ODDR is
  constant C_ACT   : std_ulogic := not to_stdulogic(IS_C_INVERTED);   -- level after the "rising" edge
  constant C_ASYNC : boolean := SRTYPE = "ASYNC";
  constant C_SAME  : boolean := DDR_CLK_EDGE = "SAME_EDGE";
begin
  assert C_SAME or DDR_CLK_EDGE = "OPPOSITE_EDGE"
    report "ODDR: unknown DDR_CLK_EDGE" severity failure;

  process (C, R, S)
    variable second : std_ulogic := to_stdulogic(INIT);
    variable q_v    : std_ulogic := to_stdulogic(INIT);
    variable first  : boolean := true;
  begin
    if first then
      first := false;
    elsif C_ASYNC and to_x01(R) = '1' then
      q_v := '0'; second := '0';
    elsif C_ASYNC and to_x01(S) = '1' then
      q_v := '1'; second := '1';
    elsif C'event and to_x01(C) = C_ACT and to_x01(C'last_value) = not C_ACT then
      if to_x01(R) = '1' then
        q_v := '0'; second := '0';
      elsif to_x01(S) = '1' then
        q_v := '1'; second := '1';
      elsif to_x01(CE) = '1' then
        q_v := to_x01(D1) xor to_stdulogic(IS_D1_INVERTED);
        if C_SAME then
          second := to_x01(D2) xor to_stdulogic(IS_D2_INVERTED);
        end if;
      end if;
    elsif C'event and to_x01(C) = not C_ACT and to_x01(C'last_value) = C_ACT then
      if to_x01(R) = '1' then
        q_v := '0'; second := '0';
      elsif to_x01(S) = '1' then
        q_v := '1'; second := '1';
      elsif to_x01(CE) = '1' then
        if not C_SAME then
          second := to_x01(D2) xor to_stdulogic(IS_D2_INVERTED);
        end if;
        q_v := second;
      end if;
    end if;
    Q <= q_v;
  end process;
end architecture;

-- ---------------------------------------------------------------- IOBUF
library ieee;
use ieee.std_logic_1164.all;

entity IOBUF is
  generic (
    DRIVE        : integer := 12;
    IBUF_LOW_PWR : boolean := true;
    IOSTANDARD   : string  := "DEFAULT";
    SLEW         : string  := "SLOW"
  );
  port (
    O  : out   std_ulogic;
    IO : inout std_logic;
    I  : in    std_ulogic;
    T  : in    std_ulogic
  );
end entity;

architecture stub of IOBUF is
begin
  with to_x01(T) select IO <=
    'Z'       when '1',
    to_x01(I) when '0',
    'X'       when others;
  O <= to_x01(IO);
end architecture;

-- ---------------------------------------------------------------- OBUFDS
library ieee;
use ieee.std_logic_1164.all;

entity OBUFDS is
  generic (
    IOSTANDARD : string := "DEFAULT";
    SLEW       : string := "SLOW"
  );
  port (
    O  : out std_ulogic;
    OB : out std_ulogic;
    I  : in  std_ulogic
  );
end entity;

architecture stub of OBUFDS is
begin
  O  <= I;
  OB <= not I;
end architecture;

-- ---------------------------------------------------------------- OSERDESE2
-- D1 leaves first. In a 10-bit pair the slave takes bits 9 and 10 on its D3 and D4
-- and hands them over on SHIFTOUT1 / SHIFTOUT2 (UG471, width expansion).
library ieee;
use ieee.std_logic_1164.all;

entity OSERDESE2 is
  generic (
    DATA_RATE_OQ       : string  := "DDR";
    DATA_RATE_TQ       : string  := "DDR";
    DATA_WIDTH         : integer := 4;
    INIT_OQ            : bit     := '0';
    INIT_TQ            : bit     := '0';
    IS_CLKDIV_INVERTED : bit     := '0';
    IS_CLK_INVERTED    : bit     := '0';
    IS_D1_INVERTED     : bit     := '0';
    IS_D2_INVERTED     : bit     := '0';
    IS_D3_INVERTED     : bit     := '0';
    IS_D4_INVERTED     : bit     := '0';
    IS_D5_INVERTED     : bit     := '0';
    IS_D6_INVERTED     : bit     := '0';
    IS_D7_INVERTED     : bit     := '0';
    IS_D8_INVERTED     : bit     := '0';
    IS_T1_INVERTED     : bit     := '0';
    IS_T2_INVERTED     : bit     := '0';
    IS_T3_INVERTED     : bit     := '0';
    IS_T4_INVERTED     : bit     := '0';
    SERDES_MODE        : string  := "MASTER";
    SRVAL_OQ           : bit     := '0';
    SRVAL_TQ           : bit     := '0';
    TBYTE_CTL          : string  := "FALSE";
    TBYTE_SRC          : string  := "FALSE";
    TRISTATE_WIDTH     : integer := 4
  );
  port (
    OFB       : out std_ulogic;
    OQ        : out std_ulogic;
    SHIFTOUT1 : out std_ulogic;
    SHIFTOUT2 : out std_ulogic;
    TBYTEOUT  : out std_ulogic;
    TFB       : out std_ulogic;
    TQ        : out std_ulogic;
    CLK       : in  std_ulogic;
    CLKDIV    : in  std_ulogic;
    D1        : in  std_ulogic;
    D2        : in  std_ulogic;
    D3        : in  std_ulogic;
    D4        : in  std_ulogic;
    D5        : in  std_ulogic;
    D6        : in  std_ulogic;
    D7        : in  std_ulogic;
    D8        : in  std_ulogic;
    OCE       : in  std_ulogic;
    RST       : in  std_ulogic;
    SHIFTIN1  : in  std_ulogic;
    SHIFTIN2  : in  std_ulogic;
    T1        : in  std_ulogic;
    T2        : in  std_ulogic;
    T3        : in  std_ulogic;
    T4        : in  std_ulogic;
    TBYTEIN   : in  std_ulogic;
    TCE       : in  std_ulogic
  );
end entity;

architecture stub of OSERDESE2 is
  constant C_DDR    : boolean := DATA_RATE_OQ = "DDR";
  constant C_MASTER : boolean := SERDES_MODE = "MASTER";
  signal clk_i, div_i : std_ulogic;
  signal d       : std_ulogic_vector(0 to 9);
  signal word    : std_ulogic_vector(0 to 9) := (others => '0');
  signal flip    : boolean := false;          -- toggles with every CLKDIV edge
  signal oq_r    : std_ulogic := to_stdulogic(INIT_OQ);
  signal tq_r    : std_ulogic := to_stdulogic(INIT_TQ);
begin
  assert DATA_WIDTH = 10 or DATA_WIDTH <= 8
    report "OSERDESE2: only widths 2..8 and 10 are modelled" severity failure;
  assert C_MASTER or SERDES_MODE = "SLAVE"
    report "OSERDESE2: unknown SERDES_MODE" severity failure;
  assert not (DATA_WIDTH = 10 and not C_DDR)
    report "OSERDESE2: 10:1 needs DATA_RATE_OQ = DDR" severity failure;

  clk_i <= CLK    when IS_CLK_INVERTED = '0'    else not CLK;
  div_i <= CLKDIV when IS_CLKDIV_INVERTED = '0' else not CLKDIV;

  d <= (D1 xor to_stdulogic(IS_D1_INVERTED), D2 xor to_stdulogic(IS_D2_INVERTED),
        D3 xor to_stdulogic(IS_D3_INVERTED), D4 xor to_stdulogic(IS_D4_INVERTED),
        D5 xor to_stdulogic(IS_D5_INVERTED), D6 xor to_stdulogic(IS_D6_INVERTED),
        D7 xor to_stdulogic(IS_D7_INVERTED), D8 xor to_stdulogic(IS_D8_INVERTED),
        SHIFTIN1, SHIFTIN2);

  SHIFTOUT1 <= '0' when C_MASTER else d(2);
  SHIFTOUT2 <= '0' when C_MASTER else d(3);

  p_word : process (div_i, RST)
  begin
    if RST = '1' then
      word <= (others => to_stdulogic(SRVAL_OQ));
    elsif rising_edge(div_i) then
      word <= d;
      flip <= not flip;
    end if;
  end process;

  p_serial : process (clk_i, RST)
    variable sh       : std_ulogic_vector(0 to 9) := (others => '0');
    variable flip_old : boolean := false;
  begin
    if RST = '1' then
      oq_r     <= to_stdulogic(SRVAL_OQ);
      sh       := (others => to_stdulogic(SRVAL_OQ));
      flip_old := flip;
    elsif rising_edge(clk_i) then
      -- the first fast edge after a CLKDIV edge starts a new word
      if flip /= flip_old then
        sh := word;
      elsif C_DDR then
        sh := sh(2 to 9) & "00";
      else
        sh := sh(1 to 9) & '0';
      end if;
      flip_old := flip;
      if OCE = '1' then
        oq_r <= sh(0);
      end if;
    elsif falling_edge(clk_i) and C_DDR and OCE = '1' then
      oq_r <= sh(1);
    end if;
  end process;

  -- three-state path: only the T1 route is modelled (BUF, or one register)
  g_tbuf : if DATA_RATE_TQ = "BUF" generate
    tq_r <= T1 xor to_stdulogic(IS_T1_INVERTED);
  end generate;
  g_treg : if DATA_RATE_TQ /= "BUF" generate
    process (div_i, RST)
    begin
      if RST = '1' then
        tq_r <= to_stdulogic(SRVAL_TQ);
      elsif rising_edge(div_i) then
        if TCE = '1' then
          tq_r <= T1 xor to_stdulogic(IS_T1_INVERTED);
        end if;
      end if;
    end process;
  end generate;

  OQ       <= oq_r;
  OFB      <= oq_r;
  TQ       <= tq_r;
  TFB      <= tq_r;
  TBYTEOUT <= '0';
end architecture;

-- ---------------------------------------------------------------- ICAPE2
-- Decodes the configuration packets it receives (type 1 writes of one word) and
-- reports WBSTAR and the IPROG command. Nothing is reconfigured.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ICAPE2 is
  generic (
    DEVICE_ID         : bit_vector := X"03651093";
    ICAP_WIDTH        : string     := "X32";
    SIM_CFG_FILE_NAME : string     := "NONE"
  );
  port (
    O     : out std_logic_vector(31 downto 0);
    CLK   : in  std_ulogic;
    CSIB  : in  std_ulogic;
    I     : in  std_logic_vector(31 downto 0);
    RDWRB : in  std_ulogic
  );
end entity;

architecture stub of ICAPE2 is
begin
  O <= (others => '1');

  process (CLK)
    variable w      : std_logic_vector(31 downto 0);
    variable synced : boolean := false;
    variable pend   : natural := 0;              -- data words still to come
    variable reg    : natural := 0;
    variable wbstar : std_logic_vector(31 downto 0) := (others => '0');
    variable rw_old : std_ulogic := '1';
    variable cs_old : std_ulogic := '1';
  begin
    if rising_edge(CLK) then
      assert not (cs_old = '0' and CSIB = '0' and rw_old /= RDWRB)
        report "ICAPE2: RDWRB changed while CSIB was low (ABORT)" severity warning;
      cs_old := CSIB;
      rw_old := RDWRB;
      if CSIB = '0' and RDWRB = '0' then
        for b in 0 to 3 loop                     -- bits are swapped within each byte
          for k in 0 to 7 loop
            w(8 * b + k) := I(8 * b + 7 - k);
          end loop;
        end loop;
        if not synced then
          synced := w = x"AA995566";
          pend   := 0;
        elsif pend > 0 then
          pend := pend - 1;
          if reg = 16 then                       -- WBSTAR
            wbstar := w;
          elsif reg = 4 then                     -- CMD
            if w(4 downto 0) = "01111" then
              report "ICAPE2: IPROG, WBSTAR = x""" & to_hstring(wbstar) & """";
            elsif w(4 downto 0) = "01101" then   -- DESYNC
              synced := false;
            end if;
          end if;
        elsif w(31 downto 27) = "00110" then     -- type 1 write
          reg  := to_integer(unsigned(w(17 downto 13)));
          pend := to_integer(unsigned(w(10 downto 0)));
        end if;
      end if;
    end if;
  end process;
end architecture;
