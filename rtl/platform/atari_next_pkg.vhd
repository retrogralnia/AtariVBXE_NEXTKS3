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

  -- One player as the Atari sees it.
  type t_player is record
    joy   : t_joy;
    fire2 : std_logic;
    fire3 : std_logic;
  end record;

  -- Pad buttons to joystick; ext: 0 A, 1 C, 2 START, 3 Mega Drive pad found.
  function map_pad(joy : t_joy; ext : std_logic_vector(3 downto 0);
                   mode : std_logic_vector(1 downto 0); no_up : std_logic) return t_player;

end package atari_next_pkg;

package body atari_next_pkg is

  -- Applies the pad mode of CFG2(3:2) and DISABLE UP (CFG2(5)) to one connector. B is always the fire button.
  function map_pad(joy : t_joy; ext : std_logic_vector(3 downto 0);
                   mode : std_logic_vector(1 downto 0); no_up : std_logic) return t_player is
    variable p : t_player := (joy => joy, fire2 => '0', fire3 => '0');
    -- up of the direction pad: can be switched off when a button of a pad is the up direction
    constant up : std_logic := joy(0) and not (no_up and ext(3));
    alias a : std_logic is ext(0);
    alias c : std_logic is ext(1);
  begin
    case mode is
      when "01" =>                                    -- A = up, C = fire 2
        p.joy(0) := up or a;
        p.fire2  := c;
      when "10" =>                                    -- A = fire 3, C = fire 2
        p.fire3  := a;
        p.fire2  := c;
      when "11" =>                                    -- C = up, A = fire 2
        p.joy(0) := up or c;
        p.fire2  := a;
      when others => null;
    end case;
    return p;
  end function;

end package body atari_next_pkg;
