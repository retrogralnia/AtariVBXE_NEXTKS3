-- Translates the ZX Next membrane into the Atari keyboard matrix, combinational.
-- Every ZX key has an entry in three tables: alone, with SYMBOL SHIFT and with CAPS SHIFT.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use work.atari_next_pkg.all;

entity keymap_zx2atari is
  port (
    zx_keys_i    : in  t_zx_keys;
    atari_keys_o : out std_logic_vector(63 downto 0);  -- index = POKEY key code
    shift_o      : out std_logic;
    ctrl_o       : out std_logic;
    break_o      : out std_logic;
    start_o      : out std_logic;
    select_o     : out std_logic;
    option_o     : out std_logic
  );
end entity keymap_zx2atari;

architecture rtl of keymap_zx2atari is

  -- Table entry: 0..63 = POKEY key code, plus C_S (with SHIFT) or C_C (with CONTROL), or one of
  -- the special entries below.
  constant C_S      : natural := 64;
  constant C_C      : natural := 128;
  constant C_NONE   : natural := 256;   -- no Atari key
  constant C_BREAK  : natural := 257;
  constant C_START  : natural := 258;
  constant C_SELECT : natural := 259;
  constant C_OPTION : natural := 260;
  constant C_CTRL   : natural := 261;   -- CONTROL alone

  subtype t_entry is natural range 0 to C_CTRL;
  type t_layer is array (0 to 55) of t_entry;

  -- POKEY key codes
  constant K_L     : natural := 0;   constant K_J     : natural := 1;
  constant K_SEMI  : natural := 2;   constant K_K     : natural := 5;
  constant K_PLUS  : natural := 6;   constant K_STAR  : natural := 7;
  constant K_O     : natural := 8;   constant K_P     : natural := 10;
  constant K_U     : natural := 11;  constant K_RET   : natural := 12;
  constant K_I     : natural := 13;  constant K_MINUS : natural := 14;
  constant K_EQ    : natural := 15;  constant K_V     : natural := 16;
  constant K_HELP  : natural := 17;  constant K_C     : natural := 18;
  constant K_B     : natural := 21;  constant K_X     : natural := 22;
  constant K_Z     : natural := 23;  constant K_4     : natural := 24;
  constant K_3     : natural := 26;  constant K_6     : natural := 27;
  constant K_ESC   : natural := 28;  constant K_5     : natural := 29;
  constant K_2     : natural := 30;  constant K_1     : natural := 31;
  constant K_COMMA : natural := 32;  constant K_SPACE : natural := 33;
  constant K_DOT   : natural := 34;  constant K_N     : natural := 35;
  constant K_M     : natural := 37;  constant K_SLASH : natural := 38;
  constant K_INV   : natural := 39;  constant K_R     : natural := 40;
  constant K_E     : natural := 42;  constant K_Y     : natural := 43;
  constant K_TAB   : natural := 44;  constant K_T     : natural := 45;
  constant K_W     : natural := 46;  constant K_Q     : natural := 47;
  constant K_9     : natural := 48;  constant K_0     : natural := 50;
  constant K_7     : natural := 51;  constant K_BS    : natural := 52;
  constant K_8     : natural := 53;  constant K_LT    : natural := 54;
  constant K_GT    : natural := 55;  constant K_F     : natural := 56;
  constant K_H     : natural := 57;  constant K_D     : natural := 58;
  constant K_CAPS  : natural := 60;  constant K_G     : natural := 61;
  constant K_S     : natural := 62;  constant K_A     : natural := 63;

  constant C_LEFT  : natural := C_C + K_PLUS;
  constant C_DOWN  : natural := C_C + K_EQ;
  constant C_UP    : natural := C_C + K_MINUS;
  constant C_RIGHT : natural := C_C + K_STAR;

  constant C_CAPS_POS : natural := 0;            -- row 0, column 0
  constant C_SYM_POS  : natural := 7 * 7 + 1;    -- row 7, column 1

  -- One line per row; columns 0-4 = ZX matrix, 5 and 6 = extra keys of the Next.
  constant C_PLAIN : t_layer := (
    C_NONE,  K_Z,    K_X, K_C, K_V,   C_CTRL,  C_UP,      -- CAPS Z X C V      EXTEND UP
    K_A,     K_S,    K_D, K_F, K_G,   K_CAPS,  K_HELP,    -- A S D F G         CAPSLOCK GRAPH
    K_Q,     K_W,    K_E, K_R, K_T,   K_TAB,   K_INV,     -- Q W E R T         TRUEVIDEO INVVIDEO
    K_1,     K_2,    K_3, K_4, K_5,   C_BREAK, K_ESC,     -- 1 2 3 4 5         BREAK EDIT
    K_0,     K_9,    K_8, K_7, K_6,   K_SEMI,  C_S + K_2, -- 0 9 8 7 6         ; "
    K_P,     K_O,    K_I, K_U, K_Y,   K_COMMA, K_DOT,     -- P O I U Y         , .
    K_RET,   K_L,    K_K, K_J, K_H,   K_BS,    C_RIGHT,   -- ENTER L K J H     DELETE RIGHT
    K_SPACE, C_NONE, K_M, K_N, K_B,   C_LEFT,  C_DOWN);   -- SPACE SYM M N B   LEFT DOWN

  -- With SYMBOL SHIFT: the character printed on the ZX key. Letters whose red legend is not a
  -- single Atari character (A E F G I Q W X) give nothing.
  constant C_SYM : t_layer := (
    C_NONE,      C_S + K_SEMI, C_NONE,      C_S + K_SLASH, K_SLASH,       C_CTRL,  C_UP,
    C_NONE,      C_S + K_EQ,   C_S + K_PLUS, C_NONE,       C_NONE,        K_CAPS,  K_HELP,
    C_NONE,      C_NONE,       C_NONE,      K_LT,          K_GT,          K_TAB,   K_INV,
    C_S + K_1,   C_S + K_8,    C_S + K_3,   C_S + K_4,     C_S + K_5,     C_BREAK, K_ESC,
    C_S + K_MINUS, C_S + K_0,  C_S + K_9,   C_S + K_7,     C_S + K_6,     K_SEMI,  C_S + K_2,
    C_S + K_2,   K_SEMI,       C_NONE,      C_S + K_DOT,   C_S + K_COMMA, K_COMMA, K_DOT,
    K_RET,       K_EQ,         K_PLUS,      K_MINUS,       C_S + K_STAR,  K_BS,    C_RIGHT,
    K_SPACE,     C_NONE,       K_DOT,       K_COMMA,       K_STAR,        C_LEFT,  C_DOWN);

  -- With CAPS SHIFT: keys with a function of their own; C_NONE = plain table plus SHIFT.
  constant C_CAPS : t_layer := (
    21 => K_ESC,  22 => K_CAPS, 23 => K_TAB, 24 => K_INV,  25 => C_LEFT,     -- 1 2 3 4 5
    28 => K_BS,   29 => K_HELP, 30 => C_RIGHT, 31 => C_UP, 32 => C_DOWN,     -- 0 9 8 7 6
    49 => C_BREAK,                                                           -- SPACE
    others => C_NONE);

  -- CAPS and SYMBOL together with 1, 2, 3 are the console keys.
  constant C_CONSOLE : t_layer := (21 => C_START, 22 => C_SELECT, 23 => C_OPTION, others => C_NONE);

begin

  process (all)
    variable caps, sym  : std_logic;
    variable caps_shift : std_logic;
    variable m          : std_logic_vector(63 downto 0);
    variable shift, ctrl, brk, sta, sel, opt : std_logic;

    -- Adds one table entry to the result if act = '1'. Entries are constants, so this is
    -- just wiring into OR gates.
    procedure add(e : t_entry; act : std_logic) is
    begin
      case e is
        when C_NONE   => null;
        when C_BREAK  => brk  := brk or act;
        when C_START  => sta  := sta or act;
        when C_SELECT => sel  := sel or act;
        when C_OPTION => opt  := opt or act;
        when C_CTRL   => ctrl := ctrl or act;
        when others   =>
          m(e mod 64) := m(e mod 64) or act;
          if (e / C_S) mod 2 = 1 then
            shift := shift or act;
          end if;
          if e / C_C = 1 then
            ctrl := ctrl or act;
          end if;
      end case;
    end procedure;
  begin
    m := (others => '0');
    shift := '0';  ctrl := '0';  brk := '0';
    sta   := '0';  sel  := '0';  opt := '0';
    caps  := zx_keys_i(C_CAPS_POS);
    sym   := zx_keys_i(C_SYM_POS);
    caps_shift := caps;

    for k in t_layer'range loop
      if C_CONSOLE(k) /= C_NONE then
        add(C_CONSOLE(k), zx_keys_i(k) and caps and sym);
        add(C_SYM(k), zx_keys_i(k) and sym and not caps);
        caps_shift := caps_shift and not zx_keys_i(k);
      else
        add(C_SYM(k), zx_keys_i(k) and sym);
      end if;
      if C_CAPS(k) /= C_NONE then
        add(C_CAPS(k), zx_keys_i(k) and caps and not sym);
        add(C_PLAIN(k), zx_keys_i(k) and not caps and not sym);
        caps_shift := caps_shift and (sym or not zx_keys_i(k));
      else
        add(C_PLAIN(k), zx_keys_i(k) and not sym);
      end if;
    end loop;

    atari_keys_o <= m;
    shift_o  <= shift or caps_shift;
    ctrl_o   <= ctrl;
    break_o  <= brk;
    start_o  <= sta;
    select_o <= sel;
    option_o <= opt;
  end process;

end architecture rtl;
