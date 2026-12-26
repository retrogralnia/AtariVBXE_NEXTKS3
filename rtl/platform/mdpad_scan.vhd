-- Reads both joystick connectors: plain joysticks and Sega Mega Drive pads (3 or 6 buttons).
-- The connectors share their input pins (joysel_o selects one) and the pad select line (pin 7).
-- Once per cycle: left and right with select high, left and right with select low, then a
-- pause with select high, in which 6-button pads reset their internal counter.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.atari_next_pkg.all;

entity mdpad_scan is
  generic (
    PHASE_BITS : positive := 10;        -- length of one phase: 2**PHASE_BITS clocks
    CYCLE_BITS : positive := 16         -- length of the cycle: 2**CYCLE_BITS clocks
  );
  port (
    clk_i    : in  std_logic;
    joyp1_i  : in  std_logic;           -- connector pins, active low
    joyp2_i  : in  std_logic;
    joyp3_i  : in  std_logic;
    joyp4_i  : in  std_logic;
    joyp6_i  : in  std_logic;
    joyp9_i  : in  std_logic;
    joysel_o : out std_logic;           -- 0 = left connector, 1 = right connector
    joyp7_o  : out std_logic;           -- select line of the pads
    joy_l_o  : out t_joy;
    joy_r_o  : out t_joy;
    ext_l_o  : out std_logic_vector(3 downto 0);  -- 3 pad present, 2 START, 1 C, 0 A
    ext_r_o  : out std_logic_vector(3 downto 0)
  );
end entity mdpad_scan;

architecture rtl of mdpad_scan is
  -- pins as a vector, '1' = active: 5 pin 9, 4 pin 6, 3..0 pins 4..1
  subtype t_pins is std_logic_vector(5 downto 0);
  signal pins_meta, pins : t_pins := (others => '0');
  attribute ASYNC_REG : string;
  attribute ASYNC_REG of pins_meta : signal is "TRUE";
  attribute ASYNC_REG of pins      : signal is "TRUE";

  signal cnt : unsigned(CYCLE_BITS - 1 downto 0) := (others => '0');
  alias  phase   : unsigned(CYCLE_BITS - PHASE_BITS - 1 downto 0) is cnt(CYCLE_BITS - 1 downto PHASE_BITS);
  alias  elapsed : unsigned(PHASE_BITS - 1 downto 0) is cnt(PHASE_BITS - 1 downto 0);

  type t_joys is array (0 to 1) of t_joy;
  type t_exts is array (0 to 1) of std_logic_vector(3 downto 0);
  signal joys : t_joys := (others => (others => '0'));
  signal exts : t_exts := (others => (others => '0'));

  signal joysel : std_logic := '0';
  signal pad_th : std_logic := '1';
begin

  process (clk_i)
    variable side : natural range 0 to 1;
    variable pad  : std_logic;
  begin
    if rising_edge(clk_i) then
      pins_meta <= not (joyp9_i & joyp6_i & joyp4_i & joyp3_i & joyp2_i & joyp1_i);
      pins      <= pins_meta;

      cnt <= cnt + 1;

      joysel <= '0';
      pad_th <= '1';
      if phase < 4 then
        joysel <= phase(0);
        pad_th <= not phase(1);

        side := to_integer(phase(0 downto 0));
        if elapsed = 2**PHASE_BITS - 1 then
          if phase(1) = '0' then
            -- select high: 1-4 directions, 6 = B, 9 = C
            joys(side)    <= pins(4) & pins(3) & pins(2) & pins(1) & pins(0);
            exts(side)(1) <= pins(5);
          else
            -- select low: only a pad pulls 3 and 4 low together; 6 = A, 9 = START
            pad := pins(2) and pins(3);
            exts(side)(3) <= pad;
            exts(side)(2) <= pad and pins(5);
            exts(side)(0) <= pad and pins(4);
          end if;
        end if;
      end if;
    end if;
  end process;

  joysel_o <= joysel;
  joyp7_o  <= pad_th;
  joy_l_o  <= joys(0);
  joy_r_o  <= joys(1);
  ext_l_o  <= exts(0);
  ext_r_o  <= exts(1);

end architecture rtl;
