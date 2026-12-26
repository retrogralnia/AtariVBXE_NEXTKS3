-- HDMI receiver as a testbench for video_a8. It works on the serial TMDS pins (character alignment
-- from the clock channel) and knows nothing about the raster counters of the transmitter; period
-- types come from preambles and guard bands. All tables and checks are written from HDMI 1.3a:
--   control periods >= 12, extended control period, preamble length 8, guard bands, TERC4,
--   D3 of channel 0, BCH(64,56) and BCH(32,24) as polynomial division, packet types, N/CTS,
--   InfoFrame checksums and contents, IEC 60958 frames (parity, channel status, block length),
--   sample rate, audio wave form, sync timing, and all pixels against the Atari source.
-- SPDX-License-Identifier: GPL-3.0-or-later

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use work.atari_next_pkg.all;

entity tb_hdmi is
  generic (
    G_FRAMES : natural := 4                 -- frames to receive (at least 3)
  );
end entity;

architecture sim of tb_hdmi is
  constant T  : time := 35260 ps;
  constant TS : time := T / 10;             -- one bit
  signal clk, clk_ser : std_logic := '0';
  signal rst   : std_logic := '1';
  signal done  : boolean := false;
  signal rgb   : t_rgb24;
  signal hs, vs, blank, scanl : std_logic := '0';
  signal aud_l, aud_r : std_logic_vector(15 downto 0) := (others => '0');
  signal vga_rgb : t_rgb24;
  signal vga_hs_n, vga_vs_n, de : std_logic;
  signal hx, oy : unsigned(9 downto 0);
  signal tmds  : std_logic_vector(29 downto 0);
  signal hp, hn : std_logic_vector(3 downto 0);
  signal x     : natural := 700;            -- position in the Atari line
  signal ln    : natural := 100;            -- Atari line
  signal cyc   : natural := 0;
  signal hs_on : std_logic := '0';          -- first lines without sync

  signal sym   : std_logic_vector(29 downto 0) := (others => '0');
  signal sym_ok : boolean := false;

  subtype t_sym is std_logic_vector(9 downto 0);
  type t_terc is array (0 to 15) of t_sym;
  constant TERC : t_terc := (              -- 5.4.3
    2#0000# => "1010011100", 2#0001# => "1001100011", 2#0010# => "1011100100", 2#0011# => "1011100010",
    2#0100# => "0101110001", 2#0101# => "0100011110", 2#0110# => "0110001110", 2#0111# => "0100111100",
    2#1000# => "1011001100", 2#1001# => "0100111001", 2#1010# => "0110011100", 2#1011# => "1011000110",
    2#1100# => "1010001110", 2#1101# => "1001110001", 2#1110# => "0101100011", 2#1111# => "1011000011");
  constant GB : t_sym := "0100110011";
  constant GA : t_sym := "1011001100";

  function ctl (s : t_sym) return integer is
  begin
    case s is
      when "1101010100" => return 0;
      when "0010101011" => return 1;
      when "0101010100" => return 2;
      when "1010101011" => return 3;
      when others       => return -1;
    end case;
  end function;
  function terc_dec (s : t_sym) return integer is
  begin
    for i in TERC'range loop if TERC(i) = s then return i; end if; end loop;
    return -1;
  end function;
  function video_dec (s : t_sym) return std_logic_vector is
    variable d, q : std_logic_vector(7 downto 0);
  begin
    d := s(7 downto 0);
    if s(9) = '1' then d := not d; end if;
    q(0) := d(0);
    for i in 1 to 7 loop
      if s(8) = '1' then q(i) := d(i) xor d(i-1); else q(i) := d(i) xnor d(i-1); end if;
    end loop;
    return q;
  end function;

  -- Remainder of the received block, first bit = highest power, by x^8 + x^7 + x^6 + 1.
  -- v(0) is the first bit on the link.
  function remainder_is_zero (v : std_logic_vector) return boolean is
    variable w : std_logic_vector(0 to v'length - 1);
  begin
    for i in w'range loop w(i) := v(v'low + i); end loop;
    for i in 0 to w'length - 9 loop
      if w(i) = '1' then
        w(i) := '0';
        w(i + 1) := not w(i + 1); w(i + 2) := not w(i + 2); w(i + 8) := not w(i + 8);
      end if;
    end loop;
    return w(w'length - 8 to w'length - 1) = x"00";
  end function;

  function pixel (l, p : natural) return t_rgb24 is
  begin
    return std_logic_vector(to_unsigned(l mod 256, 8)) & std_logic_vector(to_unsigned(p / 2 * 73 mod 65536, 16));
  end function;
begin
  clk     <= not clk after T / 2 when not done;
  clk_ser <= not clk_ser after T / 10 when not done;
  rst     <= '0' after 1 us;
  hs_on   <= '1' after 5 * 1824 * T;

  dut : entity work.video_a8
    port map (
      clk_i => clk, clk_ser_i => clk_ser, rst_i => rst,
      rgb_i => rgb, hs_i => hs, vs_i => vs, blank_i => blank, scanlines_i => scanl,
      aud_l_i => aud_l, aud_r_i => aud_r,
      vga_rgb_o => vga_rgb, vga_hs_n_o => vga_hs_n, vga_vs_n_o => vga_vs_n,
      de_o => de, hx_o => hx, oy_o => oy, tmds_o => tmds, hdmi_p_o => hp, hdmi_n_o => hn);

  ---------------------------------------------------------------- Atari source
  process (clk)
    variable ph : real;
  begin
    if rising_edge(clk) then
      cyc <= cyc + 1;
      if x = 1823 then
        x <= 0;
        if ln = 311 then ln <= 0; else ln <= ln + 1; end if;
      else
        x <= x + 1;
      end if;
      if cyc mod 16 = 0 then
        ph := real(cyc) / 28359375.0 * MATH_2_PI;
        aud_l <= std_logic_vector(to_signed(integer(20000.0 * sin(1000.0 * ph)), 16));
        aud_r <= std_logic_vector(to_signed(integer(32767.0 * sin(3000.0 * ph)), 16));
      end if;
    end if;
  end process;
  hs    <= hs_on when x < 128 else '0';
  vs    <= '1' when ln >= 270 and ln < 273 else '0';
  blank <= '1' when x < 220 else '0';
  rgb   <= pixel(ln, x);

  ---------------------------------------------------------------- VGA side: picture and OY/X0
  process
    variable ph, frames : natural := 0;
    variable l, last_oy : integer := 0;
    variable bad : natural := 0;
  begin
    wait until rising_edge(clk) and vs = '1';
    wait for 20 * T;
    for i in 1 to 2 * 624 * 912 loop
      wait until rising_edge(clk);
      if de = '1' then
        l  := (269 + (to_integer(oy) + 624 - 580) / 2) mod 312;
        ph := 2 * (160 + to_integer(hx));
        assert vga_rgb = pixel(l, ph) or (ph / 2 = 110 - 1)
          report "31 kHz pixel: x " & integer'image(to_integer(hx)) & " y " & integer'image(to_integer(oy)) severity failure;
      else
        assert vga_rgb = x"000000" report "blanking not black" severity failure;
      end if;
      assert (vga_hs_n = '0') = (hx >= 732 and hx < 796) report "HSYNC position" severity failure;
    end loop;
    report "31 kHz picture: two frames correct";
    wait;
  end process;

  ---------------------------------------------------------------- deserialiser
  process
    variable ck, d0, d1, d2 : std_logic_vector(9 downto 0) := (others => '0');
    variable n, locked : integer := 0;
    variable s : std_logic_vector(29 downto 0);
  begin
    wait until rst = '0';
    wait for 40 * T + TS / 2;
    loop
      ck := hp(3) & ck(9 downto 1);
      d2 := hp(2) & d2(9 downto 1);
      d1 := hp(1) & d1(9 downto 1);
      d0 := hp(0) & d0(9 downto 1);
      assert hn = not hp report "differential pair" severity failure;
      n := n + 1;
      -- the clock pattern gives the start of the character
      if ck = "1111100000" then
        assert locked = 0 or n = 10 report "clock channel period" severity failure;
        locked := 1; n := 0;
        s := d2 & d1 & d0;
        sym <= s;
        sym_ok <= true;
      end if;
      wait for TS;
      exit when done;
    end loop;
    wait;
  end process;

  ---------------------------------------------------------------- receiver
  process
    type t_state is (S_SEARCH, S_CONTROL, S_VGUARD, S_VIDEO, S_IGUARD, S_PACKET, S_TRAIL);
    variable st : t_state := S_SEARCH;
    variable c0, c1, c2 : t_sym;
    variable t0, t1, t2, k0, k1, k2, code : integer;
    variable run, pre, pre_code, n, pk_in_isl : integer := 0;
    variable h, v, hq, vq : std_logic := '1';
    variable since_ext, max_ext, min_ctl : integer := 0;
    variable px, lines, act_lines, isl, frames : integer := 0;
    variable tick, h_fall, h_len, v_lines, v_fall : integer := 0;
    variable hdr : std_logic_vector(31 downto 0);
    type t_subs is array (0 to 3) of std_logic_vector(63 downto 0);
    variable sp : t_subs;
    variable on_v : boolean := false;
    variable started : boolean := false;
    variable y : integer := -1;
    -- packets
    variable n_null, n_acr, n_avi, n_aif, n_aud, n_smp : integer := 0;
    variable cts, cts_sum, cts_n, cts_first, cts_last, sum, nn : integer := 0;
    variable b : integer;
    variable frame : integer := -1;       -- IEC 60958 frame number
    variable blocks : integer := 0;
    variable cs_l, cs_r : std_logic_vector(0 to 191) := (others => '0');
    variable par : std_logic;
    variable sl, sr : integer;
    variable first_t, last_t : integer := 0;
    -- wave form
    constant C_FIT : integer := 2400;
    type t_wave is array (0 to C_FIT - 1) of real;
    variable wl, wr : t_wave;
    variable nw : integer := 0;
    variable avi_t, aif_t, avi_gap, aif_gap : integer := 0;

    procedure byte_sum (len : integer) is
    begin
      sum := 0;
      for i in 0 to 2 loop sum := sum + to_integer(unsigned(hdr(8 * i + 7 downto 8 * i))); end loop;
      for i in 0 to 27 loop
        b := to_integer(unsigned(sp(i / 7)(8 * (i mod 7) + 7 downto 8 * (i mod 7))));
        if i <= len then sum := sum + b;
        else assert b = 0 report "InfoFrame reserved byte" severity failure; end if;
      end loop;
      assert sum mod 256 = 0 report "InfoFrame checksum" severity failure;
    end procedure;
    impure function pb (i : integer) return std_logic_vector is
      variable r : std_logic_vector(7 downto 0);
    begin
      r := sp(i / 7)(8 * (i mod 7) + 7 downto 8 * (i mod 7));
      return r;
    end function;

    procedure packet is
    begin
      assert remainder_is_zero(hdr) report "header ECC" severity failure;
      for s in 0 to 3 loop
        assert remainder_is_zero(sp(s)) report "subpacket ECC" severity failure;
      end loop;
      case hdr(7 downto 0) is
        when x"00" =>
          n_null := n_null + 1;
          assert hdr = x"00000000" and sp = (sp'range => x"0000000000000000") report "null packet" severity failure;
        when x"01" =>
          assert sp(0) = sp(1) and sp(0) = sp(2) and sp(0) = sp(3) report "ACR subpackets" severity failure;
          assert sp(0)(7 downto 0) = x"00" and sp(0)(15 downto 12) = "0000" and sp(0)(39 downto 36) = "0000"
            report "ACR reserved bits" severity failure;
          cts := to_integer(unsigned(std_logic_vector'(sp(0)(11 downto 8) & sp(0)(23 downto 16) & sp(0)(31 downto 24))));
          nn  := to_integer(unsigned(std_logic_vector'(sp(0)(35 downto 32) & sp(0)(47 downto 40) & sp(0)(55 downto 48))));
          assert nn = 6144 and (cts = 28359 or cts = 28360) report "N/CTS value" severity failure;
          if n_acr = 0 then cts_first := tick; else
            if cts_n < 32 then cts_sum := cts_sum + cts; cts_n := cts_n + 1; end if;
          end if;
          cts_last := tick;
          n_acr := n_acr + 1;
        when x"02" =>
          n_aud := n_aud + 1;
          assert hdr(12) = '0' and hdr(15 downto 13) = "000" and hdr(19 downto 16) = "0000"
            report "audio header" severity failure;
          assert hdr(11 downto 8) = "0001" or hdr(11 downto 8) = "0011" or hdr(11 downto 8) = "0111" or
                 hdr(11 downto 8) = "1111" report "sample_present" severity failure;
          for s in 0 to 3 loop
            if hdr(8 + s) = '1' then
              if hdr(20 + s) = '1' then
                assert frame = -1 or frame = 191 report "block length" severity failure;
                if frame = 191 then
                  blocks := blocks + 1;
                  for i in 0 to 191 loop
                    -- bit 2, channel number 20-23, 48 kHz 24-27, word length 32-35
                    assert (cs_l(i) = '1') = (i = 2 or i = 20 or i = 25 or i = 33)
                      report "channel status L bit " & integer'image(i) severity failure;
                    assert (cs_r(i) = '1') = (i = 2 or i = 21 or i = 25 or i = 33)
                      report "channel status R bit " & integer'image(i) severity failure;
                  end loop;
                end if;
                frame := 0;
              elsif frame >= 0 then
                frame := frame + 1;
                assert frame < 192 report "B bit missing" severity failure;
              end if;
              if frame >= 0 then cs_l(frame) := sp(s)(50); cs_r(frame) := sp(s)(54); end if;
              assert sp(s)(49 downto 48) = "00" and sp(s)(53 downto 52) = "00" report "V/U bits" severity failure;
              par := '0';
              for i in 0 to 23 loop par := par xor sp(s)(i); end loop;
              for i in 48 to 51 loop par := par xor sp(s)(i); end loop;
              assert par = '0' report "parity L" severity failure;
              par := '0';
              for i in 24 to 47 loop par := par xor sp(s)(i); end loop;
              for i in 52 to 55 loop par := par xor sp(s)(i); end loop;
              assert par = '0' report "parity R" severity failure;
              assert sp(s)(7 downto 0) = x"00" and sp(s)(31 downto 24) = x"00" report "16 bit sample" severity failure;
              sl := to_integer(signed(sp(s)(23 downto 8)));
              sr := to_integer(signed(sp(s)(47 downto 32)));
              if n_smp = 0 then first_t := tick; end if;
              last_t := tick;
              n_smp := n_smp + 1;
              if n_smp > 100 and nw < C_FIT then
                wl(nw) := real(sl); wr(nw) := real(sr); nw := nw + 1;
              end if;
            else
              assert sp(s) = x"0000000000000000" and hdr(20 + s) = '0' report "unused subpacket" severity failure;
            end if;
          end loop;
        when x"82" =>
          n_avi := n_avi + 1;
          if n_avi > 1 and tick - avi_t > avi_gap then avi_gap := tick - avi_t; end if;
          avi_t := tick;
          assert hdr(23 downto 8) = x"0D02" report "AVI header" severity failure;
          byte_sum(13);
          assert pb(1)(6 downto 5) = "00" and pb(1)(7) = '0' and pb(2)(5 downto 4) = "01" and pb(4) = x"00" and pb(5) = x"00"
            report "AVI contents" severity failure;
        when x"84" =>
          n_aif := n_aif + 1;
          if n_aif > 1 and tick - aif_t > aif_gap then aif_gap := tick - aif_t; end if;
          aif_t := tick;
          assert hdr(23 downto 8) = x"0A01" report "audio InfoFrame header" severity failure;
          byte_sum(10);
          assert pb(1) = x"01" and pb(2) = x"00" and pb(3) = x"00" and pb(4) = x"00" and pb(5) = x"00"
            report "audio InfoFrame contents" severity failure;
        when others =>
          report "unknown packet type" severity failure;
      end case;
    end procedure;

    procedure sine_check (w : t_wave; f, amp : real; name : string) is
      variable s, c, e, a, d : real := 0.0;
    begin
      for i in w'range loop
        s := s + w(i) * sin(MATH_2_PI * f * real(i) / 48000.0);
        c := c + w(i) * cos(MATH_2_PI * f * real(i) / 48000.0);
      end loop;
      s := 2.0 * s / real(C_FIT); c := 2.0 * c / real(C_FIT);
      for i in w'range loop
        d := w(i) - s * sin(MATH_2_PI * f * real(i) / 48000.0) - c * cos(MATH_2_PI * f * real(i) / 48000.0);
        e := e + d * d;
      end loop;
      a := sqrt(s * s + c * c); e := sqrt(e / real(C_FIT));
      report name & ": amplitude " & integer'image(integer(a)) & ", rms error x1000 " & integer'image(integer(1000.0 * e));
      assert abs (a - amp) < 0.01 * amp and e < 3.0 report "audio wave form" severity failure;
    end procedure;
  begin
    -- start after the first VSYNC, when the raster is locked
    wait until rising_edge(clk) and vs = '1';
    wait until rising_edge(clk) and vs = '0';
    loop
      wait until rising_edge(clk);
      tick := tick + 1;
      c2 := sym(29 downto 20); c1 := sym(19 downto 10); c0 := sym(9 downto 0);
      k0 := ctl(c0); k1 := ctl(c1); k2 := ctl(c2);
      t0 := terc_dec(c0); t1 := terc_dec(c1); t2 := terc_dec(c2);
      hq := h; vq := v;
      since_ext := since_ext + 1;

      if st = S_SEARCH then
        if k0 >= 0 and k1 >= 0 and k2 >= 0 then run := run + 1; else run := 0; end if;
        if run = 40 then st := S_CONTROL; since_ext := 0; min_ctl := 1000; pre := 0; tick := 0; end if;
      elsif st = S_CONTROL then
        if k0 >= 0 and k1 >= 0 and k2 >= 0 then
          run  := run + 1;
          if run >= 32 then
            if since_ext > max_ext then max_ext := since_ext; end if;
            since_ext := 0;
          end if;
          code := k2 * 4 + k1;            -- CTL3 CTL2 CTL1 CTL0
          assert code = 0 or code = 1 or code = 5 report "CTL code" severity failure;
          if code /= 0 then
            assert pre = 0 or pre_code = code report "preamble changes" severity failure;
            pre := pre + 1; pre_code := code;
          else
            assert pre = 0 report "preamble without data period" severity failure;
          end if;
        else
          if run < min_ctl then min_ctl := run; end if;
          assert run >= 12 report "control period too short" severity failure;
          assert pre = 8 report "preamble length" severity failure;
          run := 0; pre := 0; n := 1;
          if pre_code = 1 then
            assert c0 = GA and c1 = GB and c2 = GA report "video guard band" severity failure;
            st := S_VGUARD;
          else
            assert t0 >= 12 and c1 = GB and c2 = GB report "island guard band" severity failure;
            st := S_IGUARD;
          end if;
        end if;
      elsif st = S_VGUARD then
        assert c0 = GA and c1 = GB and c2 = GA report "video guard band 2" severity failure;
        st := S_VIDEO; px := 0;
      elsif st = S_VIDEO then
        if k0 >= 0 or k1 >= 0 or k2 >= 0 then
          assert k0 >= 0 and k1 = 0 and k2 = 0 report "end of video" severity failure;
          assert px = 720 report "active pixels " & integer'image(px) severity failure;
          st := S_CONTROL; run := 1; pre := 0;
          act_lines := act_lines + 1;
        else
          if started then
            assert std_logic_vector'(video_dec(c2) & video_dec(c1) & video_dec(c0)) =
                   pixel((269 + (y + 624 - 580) / 2) mod 312, 2 * (160 + px))
              report "HDMI pixel x " & integer'image(px) & " y " & integer'image(y) severity failure;
          end if;
          px := px + 1;
        end if;
      elsif st = S_IGUARD then
        assert t0 >= 12 and c1 = GB and c2 = GB report "island guard band 2" severity failure;
        st := S_PACKET; n := 0; pk_in_isl := 0; isl := isl + 1;
      elsif st = S_PACKET then
        if n = 0 and pk_in_isl > 0 and c1 = GB then
          assert t0 >= 12 and c2 = GB report "trailing guard band" severity failure;
          st := S_TRAIL;
        else
          assert t0 >= 0 and t1 >= 0 and t2 >= 0 report "not a TERC4 code" severity failure;
          assert (t0 >= 8) = not (n = 0 and pk_in_isl = 0) report "channel 0 D3" severity failure;
          hdr(n) := to_unsigned(t0, 4)(2);
          for s in 0 to 3 loop
            sp(s)(2 * n)     := to_unsigned(t1, 4)(s);
            sp(s)(2 * n + 1) := to_unsigned(t2, 4)(s);
          end loop;
          n := n + 1;
          if n = 32 then
            packet;
            n := 0; pk_in_isl := pk_in_isl + 1;
            assert pk_in_isl <= 18 report "island too long" severity failure;
          end if;
        end if;
      elsif st = S_TRAIL then
        assert t0 >= 12 and c1 = GB and c2 = GB report "trailing guard band 2" severity failure;
        st := S_CONTROL; run := 0; pre := 0;
      end if;

      -- syncs from channel 0
      if st = S_CONTROL and k0 >= 0 then
        h := to_unsigned(k0, 2)(0); v := to_unsigned(k0, 2)(1);
      elsif st = S_IGUARD or st = S_PACKET or st = S_TRAIL then
        h := to_unsigned(t0, 4)(0); v := to_unsigned(t0, 4)(1);
      end if;
      if st /= S_SEARCH then
        if hq = '1' and h = '0' then
          assert h_fall = 0 or tick - h_fall = 912 report "HSYNC period" severity failure;
          -- 12 characters after the video, or 836 after the island of a line without video before
          assert st = S_CONTROL and (run = 13 or run = 837 or isl < 2)
            report "HSYNC position " & integer'image(run) severity failure;
          h_fall := tick; lines := lines + 1; v_lines := v_lines + 1;
          if y >= 0 then y := (y + 1) mod 624; end if;    -- line that follows this HSYNC
        end if;
        if hq = '0' and h = '1' and h_fall /= 0 then
          assert tick - h_fall = 64 report "HSYNC length" severity failure;
        end if;
        if vq = '1' and v = '0' and lines > 1 then
          assert h_fall = tick report "VSYNC start not at HSYNC start" severity failure;
          if frames > 0 then
            assert tick - v_fall = 624 * 912 and act_lines = 576 report "frame length" severity failure;
          end if;
          y := 582; started := true;       -- starts in line 581
          v_fall := tick; frames := frames + 1; act_lines := 0;
          exit when frames = G_FRAMES + 1;
        end if;
        if vq = '0' and v = '1' and frames > 0 then
          assert h_fall = tick and tick - v_fall = 5 * 912 report "VSYNC length" severity failure;
        end if;
      end if;
    end loop;

    report "frames " & integer'image(G_FRAMES) & ", islands " & integer'image(isl) & ", packets: audio " &
      integer'image(n_aud) & ", ACR " & integer'image(n_acr) & ", AVI " & integer'image(n_avi) &
      ", audio InfoFrame " & integer'image(n_aif) & ", null " & integer'image(n_null);
    report "shortest control period " & integer'image(min_ctl) & ", longest time between extended ones " & integer'image(max_ext);
    report "samples " & integer'image(n_smp) & " in " & integer'image(last_t - first_t) & " clocks, blocks " & integer'image(blocks);
    report "CTS sum of 32 values " & integer'image(cts_sum) & ", ACR interval x1000 " &
      integer'image(integer(1000.0 * real(cts_last - cts_first) / real(n_acr - 1)));
    -- rate: 75625/128 clocks per sample; the packet position adds at most one line
    assert abs (real(n_smp - 1) * 75625.0 / 128.0 - real(last_t - first_t)) < 1600.0 report "sample rate" severity failure;
    assert cts_n = 32 and cts_sum = 32 * 28359 + 12 report "CTS average" severity failure;
    assert abs (real(n_acr - 1) * 28359.375 - real(cts_last - cts_first)) < 1000.0 report "ACR rate" severity failure;
    assert n_avi >= G_FRAMES and n_aif >= G_FRAMES and avi_gap <= 625 * 912 and aif_gap <= 625 * 912
      report "InfoFrame rate" severity failure;
    assert max_ext < 1417968 report "extended control period" severity failure;   -- 50 ms
    assert blocks >= 3 and nw = C_FIT report "too few samples" severity failure;
    sine_check(wl, 1000.0, 20000.0, "left  1 kHz");
    sine_check(wr, 3000.0, 32767.0, "right 3 kHz");
    report "TB_HDMI: PASS";
    done <= true;
    wait;
  end process;

  -- the observation port must show the same symbols as the pins
  process (clk)
    variable hist : std_logic_vector(5 * 30 - 1 downto 0) := (others => '0');
    variable lag, seen : integer := -1;
  begin
    if rising_edge(clk) and sym_ok and not done then
      if lag < 0 then
        for i in 0 to 4 loop
          if hist(30 * i + 29 downto 30 * i) = sym and sym(9 downto 0) /= hist(39 downto 30) then lag := i; end if;
        end loop;
      elsif cyc > 20000 then
        assert hist(30 * lag + 29 downto 30 * lag) = sym report "tmds_o differs from the pins" severity failure;
      end if;
      hist := hist(4 * 30 - 1 downto 0) & tmds;
    end if;
  end process;
end architecture;
