-- Shared constants and types of the Atari XL/XE + VBXE core for the ZX Spectrum Next.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;

package atari_next_pkg is

  -- Frequency of the main clock (50 MHz / 2 * 45.375 / 40).
  constant C_CLK_SYS_HZ : natural := 28359375;

  -- Membrane state, index = row * 7 + column, '1' = pressed.
  subtype t_zx_keys is std_logic_vector(55 downto 0);

  -- Joystick: 4 fire, 3 right, 2 left, 1 down, 0 up; '1' = active.
  subtype t_joy is std_logic_vector(4 downto 0);

  -- Colour: R 23:16, G 15:8, B 7:0.
  subtype t_rgb24 is std_logic_vector(23 downto 0);

end package atari_next_pkg;
