-- Packet source for the HDMI data islands (HDMI 1.3a, 5.2.3, 5.3, 7, 8.2). Every island has
-- two packets:
--   slot 0  Audio Sample Packet with one or two stereo samples (null packet if there is none)
--   slot 1  Audio Clock Regeneration, AVI InfoFrame, Audio InfoFrame, or a null packet
-- The packets of slot 1 are constant, so they are stored ready for transmission, ECC included.
-- load_i starts the preparation at least 4 clocks before run_i, which is high for the 64 characters.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hdmi_packets is
  generic (
    G_VIC : natural := 0
  );
  port (
    clk_i      : in  std_logic;
    rst_i      : in  std_logic;
    -- 48 kHz audio
    valid_i    : in  std_logic;
    l_i        : in  std_logic_vector(15 downto 0);
    r_i        : in  std_logic_vector(15 downto 0);
    acr_i      : in  std_logic;                       -- new CTS value
    acr_long_i : in  std_logic;                       -- 1 = 28360, 0 = 28359
    -- island control
    info_i     : in  std_logic;                       -- once per frame: send the InfoFrames
    load_i     : in  std_logic;
    run_i      : in  std_logic;
    header_o   : out std_logic;                       -- channel 0, D2
    even_o     : out std_logic_vector(3 downto 0);    -- channel 1: even bits of subpackets 3..0
    odd_o      : out std_logic_vector(3 downto 0)     -- channel 2: odd bits
  );
end entity hdmi_packets;

architecture rtl of hdmi_packets is

  subtype t_byte is std_logic_vector(7 downto 0);
  type t_bytes is array (natural range <>) of t_byte;

  -- BCH parity register, G(x) = 1 + x^6 + x^7 + x^8; bit 0 is the oldest and is sent first.
  function ecc_step (ecc : t_byte; d : std_logic) return t_byte is
    variable f : std_logic;
  begin
    f := ecc(0) xor d;
    return f & ecc(7 downto 3) & (ecc(2) xor f) & (ecc(1) xor f);
  end function;

  ---------------------------------------------------------------- constant packets
  constant C_NULL : natural := 0;
  constant C_ACR0 : natural := 1;       -- CTS 28359
  constant C_ACR1 : natural := 2;       -- CTS 28360
  constant C_AVI  : natural := 3;
  constant C_AIF  : natural := 4;
  constant C_N    : natural := 6144;
  constant C_CTS  : natural := 28359;

  type t_store is array (0 to 255) of std_logic_vector(8 downto 0);  -- header, odd, even

  function make_store return t_store is
    variable store : t_store := (others => (others => '0'));
    variable hb    : t_bytes(0 to 2);
    variable pb    : t_bytes(0 to 27);
    variable ecc   : t_byte;
    variable num   : unsigned(19 downto 0);
    variable sum   : unsigned(7 downto 0);
    variable cell  : std_logic_vector(8 downto 0);
    variable bits  : std_logic_vector(63 downto 0);
  begin
    for sel in C_ACR0 to C_AIF loop
      hb := (others => x"00");
      pb := (others => x"00");
      if sel = C_ACR0 or sel = C_ACR1 then
        hb(0) := x"01";
        for s in 0 to 3 loop
          num := to_unsigned(C_CTS, 20);
          if sel = C_ACR1 then num := to_unsigned(C_CTS + 1, 20); end if;
          pb(7 * s + 1) := "0000" & std_logic_vector(num(19 downto 16));
          pb(7 * s + 2) := std_logic_vector(num(15 downto 8));
          pb(7 * s + 3) := std_logic_vector(num(7 downto 0));
          num := to_unsigned(C_N, 20);
          pb(7 * s + 4) := "0000" & std_logic_vector(num(19 downto 16));
          pb(7 * s + 5) := std_logic_vector(num(15 downto 8));
          pb(7 * s + 6) := std_logic_vector(num(7 downto 0));
        end loop;
      else
        if sel = C_AVI then
          hb    := (x"82", x"02", x"0D");
          pb(1) := x"12";               -- RGB, active format valid, no bars, underscanned
          pb(2) := x"18";               -- no colorimetry data, 4:3, active format = picture
          pb(4) := std_logic_vector(to_unsigned(G_VIC, 8));
        else
          hb    := (x"84", x"01", x"0A");
          pb(1) := x"01";               -- 2 channels, everything else in the stream header
        end if;
        sum := (others => '0');
        for i in 0 to 2 loop sum := sum + unsigned(hb(i)); end loop;
        for i in 1 to 27 loop sum := sum + unsigned(pb(i)); end loop;
        pb(0) := std_logic_vector(0 - sum);
      end if;

      -- header with parity: one bit per character
      ecc := x"00";
      for i in 0 to 23 loop
        cell    := (others => '0');
        cell(8) := hb(i / 8)(i mod 8);
        store(32 * sel + i) := cell;
        ecc := ecc_step(ecc, hb(i / 8)(i mod 8));
      end loop;
      for i in 0 to 7 loop
        cell    := (others => '0');
        cell(8) := ecc(i);
        store(32 * sel + 24 + i) := cell;
      end loop;
      -- subpackets with parity: two bits per character
      for s in 0 to 3 loop
        ecc := x"00";
        for i in 0 to 55 loop
          bits(i) := pb(7 * s + i / 8)(i mod 8);
          ecc := ecc_step(ecc, bits(i));
        end loop;
        bits(63 downto 56) := ecc;
        for i in 0 to 31 loop
          cell        := store(32 * sel + i);
          cell(s)     := bits(2 * i);
          cell(4 + s) := bits(2 * i + 1);
          store(32 * sel + i) := cell;
        end loop;
      end loop;
    end loop;
    return store;
  end function;

  constant C_STORE : t_store := make_store;

  signal acr_wait, acr_long       : std_logic := '0';
  signal avi_wait, aif_wait       : std_logic := '0';
  signal sel                      : unsigned(2 downto 0) := (others => '0');
  signal stored                   : std_logic_vector(8 downto 0);

  ---------------------------------------------------------------- audio samples
  type t_fifo is array (0 to 7) of std_logic_vector(31 downto 0);
  signal fifo : t_fifo := (others => (others => '0'));
  attribute ram_style : string;
  attribute ram_style of fifo : signal is "distributed";
  signal wr, rd   : unsigned(3 downto 0) := (others => '0');
  signal level    : unsigned(3 downto 0);
  signal frame    : unsigned(7 downto 0) := (others => '0');   -- in the 192-frame block
  signal load_q   : std_logic_vector(1 to 2) := (others => '0');
  signal have, start : std_logic_vector(1 downto 0) := (others => '0');

  type t_sub is array (0 to 1) of std_logic_vector(55 downto 0);
  type t_ecc is array (0 to 1) of t_byte;
  signal sub      : t_sub := (others => (others => '0'));
  signal sub_ecc  : t_ecc := (others => (others => '0'));
  signal head     : std_logic_vector(23 downto 0) := (others => '0');
  signal head_ecc : t_byte := (others => '0');
  signal pos      : unsigned(5 downto 0) := (others => '0');   -- character in the island

  -- IEC 60958-3 channel status: consumer, linear PCM, no copyright, channel number, 48 kHz, 16 bit
  function status_bit (n : unsigned(7 downto 0); right : boolean) return std_logic is
  begin
    case to_integer(n) is
      when 2      => return '1';                  -- copying permitted
      when 20     => if right then return '0'; else return '1'; end if;   -- channel 1
      when 21     => if right then return '1'; else return '0'; end if;   -- channel 2
      when 25     => return '1';                  -- bits 24-27 "0100": 48 kHz
      when 33     => return '1';                  -- bits 32-35 "0100": 16 of 20 bits
      when others => return '0';
    end case;
  end function;

  function parity (v : std_logic_vector; c : std_logic) return std_logic is
    variable p : std_logic := c;
  begin
    for i in v'range loop p := p xor v(i); end loop;
    return p;
  end function;

  function subframes (l, r : std_logic_vector(15 downto 0); n : unsigned(7 downto 0))
    return std_logic_vector is
    variable cl, cr : std_logic;
  begin
    cl := status_bit(n, false);
    cr := status_bit(n, true);
    -- P, C, U, V of both channels, then the 24-bit words with the sample at the top
    return parity(r, cr) & cr & "00" & parity(l, cl) & cl & "00" & r & x"00" & l & x"00";
  end function;

begin

  level  <= wr - rd;
  stored <= C_STORE(to_integer(sel & pos(4 downto 0)));

  process (clk_i)
    variable word  : std_logic_vector(31 downto 0);
    variable which : natural range 0 to 1;
    variable e     : t_byte;
  begin
    if rising_edge(clk_i) then
      -- requests
      if info_i = '1' then
        avi_wait <= '1';
        aif_wait <= '1';
      end if;
      if load_i = '1' then
        if acr_wait = '1' then
          acr_wait <= '0';
          if acr_long = '1' then sel <= to_unsigned(C_ACR1, 3); else sel <= to_unsigned(C_ACR0, 3); end if;
        elsif avi_wait = '1' then
          avi_wait <= '0';
          sel <= to_unsigned(C_AVI, 3);
        elsif aif_wait = '1' then
          aif_wait <= '0';
          sel <= to_unsigned(C_AIF, 3);
        else
          sel <= to_unsigned(C_NULL, 3);
        end if;
      end if;
      if acr_i = '1' then
        acr_wait <= '1';
        acr_long <= acr_long_i;
      end if;

      -- FIFO input; a full FIFO (no islands for a long time) drops new samples
      if valid_i = '1' and level < 8 then
        fifo(to_integer(wr(2 downto 0))) <= l_i & r_i;
        wr <= wr + 1;
      end if;

      -- take up to two samples in two clocks
      load_q <= load_i & load_q(1);
      if load_i = '1' or load_q(1) = '1' then
        which := 0;
        if load_i = '0' then which := 1; end if;
        word := fifo(to_integer(rd(2 downto 0)));
        sub_ecc(which) <= (others => '0');
        if level /= 0 then
          sub(which)   <= subframes(word(31 downto 16), word(15 downto 0), frame);
          have(which)  <= '1';
          start(which) <= '0';
          if frame = 0 then start(which) <= '1'; end if;
          rd <= rd + 1;
          if frame = 191 then frame <= (others => '0'); else frame <= frame + 1; end if;
        else
          sub(which)   <= (others => '0');
          have(which)  <= '0';
          start(which) <= '0';
        end if;
      end if;
      if load_q(2) = '1' then
        head_ecc <= (others => '0');
        if have(0) = '1' then
          head <= "00" & start & "0000" & "000000" & have & x"02";
        else
          head <= (others => '0');      -- null packet
        end if;
      end if;

      -- transmission of slot 0
      if run_i = '1' then
        pos <= pos + 1;
        if pos(5) = '0' then
          for s in 0 to 1 loop
            if pos(4 downto 0) < 28 then
              sub(s)     <= "00" & sub(s)(55 downto 2);
              e          := ecc_step(sub_ecc(s), sub(s)(0));
              sub_ecc(s) <= ecc_step(e, sub(s)(1));
            else
              sub_ecc(s) <= "00" & sub_ecc(s)(7 downto 2);
            end if;
          end loop;
          if pos(4 downto 0) < 24 then
            head     <= '0' & head(23 downto 1);
            head_ecc <= ecc_step(head_ecc, head(0));
          else
            head_ecc <= '0' & head_ecc(7 downto 1);
          end if;
        end if;
      else
        pos <= (others => '0');
      end if;

      if rst_i = '1' then
        wr <= (others => '0');
        rd <= (others => '0');
        frame <= (others => '0');
        load_q <= (others => '0');
        acr_wait <= '0';
        avi_wait <= '0';
        aif_wait <= '0';
      end if;
    end if;
  end process;

  process (all)
  begin
    if pos(5) = '1' then
      header_o <= stored(8);
      odd_o    <= stored(7 downto 4);
      even_o   <= stored(3 downto 0);
    else
      even_o <= "0000";
      odd_o  <= "0000";
      for s in 0 to 1 loop
        if pos(4 downto 0) < 28 then
          even_o(s) <= sub(s)(0);
          odd_o(s)  <= sub(s)(1);
        else
          even_o(s) <= sub_ecc(s)(0);
          odd_o(s)  <= sub_ecc(s)(1);
        end if;
      end loop;
      if pos(4 downto 0) < 24 then header_o <= head(0); else header_o <= head_ecc(0); end if;
    end if;
  end process;

end architecture rtl;
