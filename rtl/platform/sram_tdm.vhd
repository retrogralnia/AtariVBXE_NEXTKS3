-- SRAM time-slot controller: one asynchronous 2M x 16 SRAM (IS61WV204816BLL-10) shared by
-- the VBXE video RAM (port V), the Atari memory bus (port A) and the OSD firmware (port O).
-- SPDX-License-Identifier: GPL-3.0-or-later
--
-- SLOTS
--   Each clk_sys period holds four clk_mem edges E0..E3 (E0 = the clk_sys edge) and two
--   SRAM slots of two clk_mem periods. The slots are offset by one clk_mem period:
--
--     clk_sys  |E0      E1      E2      E3      |E0      E1
--     pins      ..V slot|---- A / O slot -------|---- V slot ----|
--     V inputs  ==== settle until E3 ===========^ (26.4 ns)
--     capture             ^V (E1+2.755)   ^A (E3+2.755)
--
--   Port V is sampled at E3 of cycle N and its data are there 2.755 ns after E1 of cycle
--   N+1, i.e. inside the cycle in which a block RAM would show them. A v_addr that depends on
--   v_rdata of the same cycle has E3 - (E1 + 2.755 ns) = 14.9 ns.
--   Port A is registered at E0 (after a full clk_sys period for the address decoder of the
--   core), drives the pins at E1, and the result is registered at the next E0.
--
-- TIMING BUDGET (clk_mem period T = 8.815 ns, S = first edge of a slot)
--   FPGA delays reported by Vivado 2026.2 for the xc7a35t-2 with the pin settings of the board
--   (LVCMOS33, 8 mA, FAST): flip-flop to pad tco = 1.0 ns (fast corner) .. 3.5 ns (slow corner),
--   0.2 ns spread between pins; pad to IOB flip-flop 0.5 .. 1.4 ns; pad to port A register at most
--   4.5 ns (bounded in the xdc file). Board: about 0.3 ns per direction (estimate).
--   read   address, LB/UB, OE change at S + tco, capture at S + 2T + 2.755 = S + 20.385 ns:
--            tco + tAA (10) + board + input delay + setup + clock uncertainty (0.3) <= 20.385
--            port V    3.5 + 10 + 0.6 + 1.4 + 0.3 = 15.8 ns, margin about 4.5 ns
--            port A/O  3.5 + 10 + 0.6 + 4.5 + 0.3 = 18.9 ns, margin about 1.4 ns (worst case)
--   hold   the next slot changes the address at S + 2T, the capture is 2.755 ns after that:
--            tco(min) 1.0 + tOHA 2.5 + board 0.6 + input(min) 0.5 = 4.6 ns > 2.755 + 0.4.
--            If the next slot is a write, OE rises too. tHZOE has no guaranteed minimum, but
--            nobody drives the bus before S + 2.5T and its capacitance keeps the level
--   write  WE falls at S + T/2 and rises at S + 3T/2; both are falling clk_mem edges, so
--          the clock duty cycle does not matter
--            tSA  = T/2 = 4.4 ns (>= 0)         tPWE = T = 8.8 ns (>= 8)
--            tAW  = 3T/2 = 13.2 ns (>= 8)       tSD  = T = 8.8 ns (>= 6)
--            tHA  = tHD = T/2 = 4.4 ns (>= 0)
--   bus    the FPGA drives from S + T/2 to S + 2T. After a read the SRAM has T/2 = 4.4 ns to
--          release the bus (tHZOE max 4..5 ns with equal pin delays); after a write the FPGA
--          releases with the same edge that enables the SRAM outputs again
--
-- GLITCHES
--   Address, LB, UB, OE and write data come straight from flip-flops (IOB), WE and the
--   three-state control from ODDR cells (one per data pin), which hold '1' after configuration.
--
-- Exceptions for the multi-cycle paths: constraints/atari_next_timing.xdc. It finds the
-- registers by their prefixes: pin_ (IOB outputs), beat_ (A/O access), vpipe_ (V access
-- attributes), vcap_ (V read data and attributes, clk_cap), acap_ (A/O read data, clk_cap).

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library unisim;
use unisim.vcomponents.all;

entity sram_tdm is
  port (
    clk_sys     : in    std_logic;
    clk_mem     : in    std_logic;                       -- 4 x clk_sys, aligned
    clk_cap     : in    std_logic;                       -- clk_mem + 112.5 degrees
    rst         : in    std_logic;
    -- V: VBXE video RAM, behaves like the block RAM large_bram
    v_addr      : in    std_logic_vector(18 downto 0);
    v_wdata     : in    std_logic_vector(7 downto 0);
    v_we        : in    std_logic;
    v_req       : in    std_logic;
    v_ready     : out   std_logic;
    v_rdata     : out   std_logic_vector(7 downto 0);
    -- A: Atari core, handshake of the MiSTer SDRAM controller
    a_req       : in    std_logic;
    a_rd        : in    std_logic;
    a_wr        : in    std_logic;
    a_addr      : in    std_logic_vector(24 downto 0);
    a_wdata     : in    std_logic_vector(31 downto 0);
    a_w8        : in    std_logic;
    a_w16       : in    std_logic;
    a_w32       : in    std_logic;
    a_rdata     : out   std_logic_vector(31 downto 0);
    a_complete  : out   std_logic;
    -- O: OSD firmware, physical byte address
    o_req       : in    std_logic;
    o_we        : in    std_logic;
    o_addr      : in    std_logic_vector(21 downto 0);
    o_wdata     : in    std_logic_vector(7 downto 0);
    o_rdata     : out   std_logic_vector(7 downto 0);
    o_ack       : out   std_logic;
    -- SRAM pins
    ram_addr_o  : out   std_logic_vector(20 downto 0);
    ram_data_io : inout std_logic_vector(15 downto 0);
    ram_cs_n_o  : out   std_logic;
    ram_oe_n_o  : out   std_logic;
    ram_we_n_o  : out   std_logic;
    ram_lb_n_o  : out   std_logic;
    ram_ub_n_o  : out   std_logic
  );
end entity;

architecture rtl of sram_tdm is

  -- Core word address (byte address / 2) to physical word address. All windows are
  -- multiples of 64 KB, so only bits 23..15 (byte address bits 24..16) are involved.
  function to_phys(core : unsigned(23 downto 0)) return std_logic_vector is
    variable bank : unsigned(8 downto 0);
    variable p    : unsigned(5 downto 0);
  begin
    bank := core(23 downto 15);
    p    := "00" & bank(3 downto 0);                      -- RAM below 1 MB, alias of unused areas
    if bank(8 downto 6) = "010" then
      if bank(4) = '0' then
        p := "10" & bank(3 downto 0);                     -- cartridge 1
      else
        p := "1111" & bank(1 downto 0);                   -- cartridge 2
      end if;
    elsif bank = 16#010# then p := "010000";              -- last 64 KB of the 1088 KB RAM
    elsif bank = 16#070# then p := "010001";              -- OS, BASIC, PBI ROM
    elsif bank(8 downto 1) = 16#24# then p := "01001" & bank(0);   -- 48,49: freezer RAM
    elsif bank = 16#04A# then p := "010100";              -- freezer ROM
    elsif bank = 16#078# then p := "010101";              -- sample RAM
    elsif bank(8 downto 1) = 16#3D# then p := "01011" & bank(0);   -- 7A,7B: SID data
    end if;
    return std_logic_vector(p) & std_logic_vector(core(14 downto 0));
  end function;

  -- ---- clk_sys: request handling, one SRAM word ("beat") per clk_sys period
  signal rst_q       : std_logic := '1';
  signal marker      : std_logic := '0';                  -- toggles at E0, gives the slot phase

  signal beat_addr   : std_logic_vector(20 downto 0) := (others => '0');
  signal beat_data   : std_logic_vector(15 downto 0) := (others => '0');
  signal beat_lane_n : std_logic_vector(1 downto 0) := "00";
  signal beat_wr     : std_logic := '0';                  -- '1' only while a write beat is valid

  signal run_a       : std_logic := '0';                  -- the current beat belongs to port A
  signal run_o       : std_logic := '0';                  -- ... to port O
  signal a_is_wr     : std_logic := '0';
  signal a_odd       : std_logic := '0';                  -- start address is odd
  signal a_index     : unsigned(1 downto 0) := "00";      -- number of the current beat
  signal a_word      : unsigned(23 downto 0) := (others => '0');            -- core word address
  signal a_left_sel  : std_logic_vector(3 downto 0) := (others => '0');     -- bytes of later beats
  signal a_left_data : std_logic_vector(31 downto 0) := (others => '0');
  signal a_idle      : std_logic := '1';
  signal a_result    : std_logic_vector(31 downto 0) := (others => '0');
  signal o_upper     : std_logic := '0';
  signal o_done      : std_logic := '0';
  signal o_pause     : std_logic := '0';
  signal o_result    : std_logic_vector(7 downto 0) := (others => '0');
  signal v_ready_r   : std_logic := '0';

  -- ---- clk_mem: slot sequencer and pins
  signal marker_q    : std_logic := '0';
  signal phase       : unsigned(1 downto 0) := "00";      -- index of the coming clk_mem edge
  signal phase_half  : unsigned(1 downto 0) := "00";      -- same, half a period later
  signal slot_first  : std_logic;                         -- coming edge starts a slot
  signal slot_v      : std_logic;                         -- that slot belongs to port V
  signal v_write     : std_logic;
  signal wr_now      : std_logic;
  signal wr_held     : std_logic := '0';                  -- the running slot is a write
  signal we_n_d1, we_n_d2, tri_d1, tri_d2 : std_logic;

  signal pin_addr    : std_logic_vector(20 downto 0) := (others => '0');
  signal pin_data    : std_logic_vector(15 downto 0) := (others => '0');
  signal pin_oe_n    : std_logic := '1';
  signal pin_lb_n    : std_logic := '1';
  signal pin_ub_n    : std_logic := '1';
  signal pad_tri     : std_logic_vector(15 downto 0);
  signal pad_in      : std_logic_vector(15 downto 0);

  signal vpipe_upper : std_logic := '0';
  signal vpipe_wr    : std_logic := '0';
  signal vpipe_data  : std_logic_vector(7 downto 0) := (others => '0');

  -- ---- clk_cap: read capture
  signal take_v      : std_logic := '0';
  signal take_a      : std_logic := '0';
  signal vcap_pad    : std_logic_vector(15 downto 0) := (others => '0');
  signal vcap_upper  : std_logic := '0';
  signal vcap_wr     : std_logic := '0';
  signal vcap_data   : std_logic_vector(7 downto 0) := (others => '0');
  signal acap_pad    : std_logic_vector(15 downto 0) := (others => '0');

  attribute IOB : string;
  attribute IOB of pin_addr : signal is "TRUE";
  attribute IOB of pin_data : signal is "TRUE";
  attribute IOB of pin_oe_n : signal is "TRUE";
  attribute IOB of pin_lb_n : signal is "TRUE";
  attribute IOB of pin_ub_n : signal is "TRUE";
  attribute IOB of vcap_pad : signal is "TRUE";
  -- An input pad has one IOB flip-flop and port V needs it: its data must stay
  -- unchanged for a whole clk_sys period. Port A captures in the fabric.
  attribute IOB of acap_pad : signal is "FALSE";

  -- keep the registers that the timing exceptions refer to
  attribute DONT_TOUCH : string;
  attribute DONT_TOUCH of pin_oe_n    : signal is "TRUE";   -- must not be merged with wr_held
  attribute DONT_TOUCH of wr_held     : signal is "TRUE";
  attribute DONT_TOUCH of beat_addr   : signal is "TRUE";
  attribute DONT_TOUCH of beat_data   : signal is "TRUE";
  attribute DONT_TOUCH of beat_lane_n : signal is "TRUE";
  attribute DONT_TOUCH of beat_wr     : signal is "TRUE";
  attribute DONT_TOUCH of vpipe_upper : signal is "TRUE";
  attribute DONT_TOUCH of vpipe_wr    : signal is "TRUE";
  attribute DONT_TOUCH of vpipe_data  : signal is "TRUE";
  attribute DONT_TOUCH of vcap_pad    : signal is "TRUE";
  attribute DONT_TOUCH of vcap_upper  : signal is "TRUE";
  attribute DONT_TOUCH of vcap_wr     : signal is "TRUE";
  attribute DONT_TOUCH of vcap_data   : signal is "TRUE";
  attribute DONT_TOUCH of acap_pad    : signal is "TRUE";

begin

  -- ===========================================================================
  -- clk_sys: ports A and O
  -- ===========================================================================
  p_ports : process (clk_sys)
    variable lanes : std_logic_vector(47 downto 0);
    variable sel   : std_logic_vector(5 downto 0);
    variable size  : std_logic_vector(3 downto 0);
    variable core  : unsigned(23 downto 0);
    variable more  : boolean;
  begin
    if rising_edge(clk_sys) then
      rst_q     <= rst;
      marker    <= not marker;
      v_ready_r <= v_req and not rst_q;

      more := run_a = '1' and a_left_sel /= "0000";

      -- ---- result of the beat that has just finished
      if run_a = '1' and a_is_wr = '0' then
        case std_logic_vector(a_index) & a_odd is
          when "000"  => a_result(15 downto 0)  <= acap_pad;
          when "010"  => a_result(31 downto 16) <= acap_pad;
          when "001"  => a_result(7 downto 0)   <= acap_pad(15 downto 8);
          when "011"  => a_result(23 downto 8)  <= acap_pad;
          when others => a_result(31 downto 24) <= acap_pad(7 downto 0);
        end case;
      end if;
      if run_a = '1' and not more then
        a_idle <= '1';
      end if;

      o_done  <= run_o;
      o_pause <= o_done;
      if run_o = '1' and beat_wr = '0' then
        if o_upper = '1' then
          o_result <= acap_pad(15 downto 8);
        else
          o_result <= acap_pad(7 downto 0);
        end if;
      end if;

      -- ---- next beat: new A request, rest of the A access, O request
      run_a   <= '0';
      run_o   <= '0';
      beat_wr <= '0';

      if a_req = '1' then
        core := unsigned(a_addr(24 downto 1));
      else
        core := a_word + 1;
      end if;

      if a_req = '1' then
        if a_w32 = '1' then
          size := "1111";
        elsif a_w16 = '1' then
          size := "0011";
        else
          size := "0001";
        end if;
        if a_addr(0) = '1' then
          lanes := x"00" & a_wdata & a_wdata(7 downto 0);
          sel   := '0' & size & '0';
        else
          lanes := x"0000" & a_wdata;
          sel   := "00" & size;
        end if;
        beat_addr   <= to_phys(core);
        beat_data   <= lanes(15 downto 0);
        beat_lane_n <= not (sel(1 downto 0) or (1 downto 0 => not a_wr));
        beat_wr     <= a_wr;
        a_word      <= core;
        a_left_data <= lanes(47 downto 16);
        a_left_sel  <= sel(5 downto 2);
        a_is_wr     <= a_wr;
        a_odd       <= a_addr(0);
        a_index     <= "00";
        a_idle      <= '0';
        run_a       <= '1';
      elsif more then
        beat_addr   <= to_phys(core);
        beat_data   <= a_left_data(15 downto 0);
        beat_lane_n <= not (a_left_sel(1 downto 0) or (1 downto 0 => not a_is_wr));
        beat_wr     <= a_is_wr;
        a_word      <= core;
        a_left_data <= x"0000" & a_left_data(31 downto 16);
        a_left_sel  <= "00" & a_left_sel(3 downto 2);
        a_index     <= a_index + 1;
        run_a       <= '1';
      elsif o_req = '1' and run_o = '0' and o_done = '0' and o_pause = '0' then
        -- not while the acknowledge is on its way and one cycle longer: o_req may
        -- still belong to the access that has just been served
        beat_addr   <= o_addr(21 downto 1);
        beat_data   <= o_wdata & o_wdata;
        beat_lane_n <= (not o_addr(0) and o_we) & (o_addr(0) and o_we);
        beat_wr     <= o_we;
        o_upper     <= o_addr(0);
        run_o       <= '1';
      end if;

      if rst_q = '1' then
        run_a   <= '0';
        run_o   <= '0';
        beat_wr <= '0';
        a_idle  <= '1';
        o_done  <= '0';
        o_pause <= '0';
      end if;
    end if;
  end process;

  a_complete <= a_idle and not a_req;
  a_rdata    <= a_result;
  o_ack      <= o_done;
  o_rdata    <= o_result;
  v_ready    <= v_ready_r;

  -- ===========================================================================
  -- clk_mem: slot sequencer, pin registers
  -- ===========================================================================
  slot_first <= phase(0);                                 -- E1 or E3
  slot_v     <= phase(1);                                 -- E3
  v_write    <= v_we and v_req and not rst_q;
  wr_now     <= v_write when slot_v = '1' else beat_wr;

  p_slots : process (clk_mem)
  begin
    if rising_edge(clk_mem) then
      -- marker changes at E0, the difference is seen at E1
      marker_q <= marker;
      if marker /= marker_q then
        phase <= "10";
      else
        phase <= phase + 1;
      end if;

      if slot_first = '1' then
        wr_held  <= wr_now;
        pin_oe_n <= wr_now;
        if slot_v = '1' then
          pin_addr <= "011" & v_addr(18 downto 1);        -- 180000-1FFFFF
          pin_data <= v_wdata & v_wdata;
          pin_lb_n <= v_write and v_addr(0);
          pin_ub_n <= v_write and not v_addr(0);
        else
          pin_addr <= beat_addr;
          pin_data <= beat_data;
          pin_lb_n <= beat_lane_n(0);
          pin_ub_n <= beat_lane_n(1);
        end if;
      end if;

      if slot_first = '1' and slot_v = '1' then
        vpipe_upper <= v_addr(0);
        vpipe_wr    <= v_write;
        vpipe_data  <= v_wdata;
      end if;
    end if;
  end process;

  -- first and second half of the clk_mem period that starts at the coming edge
  we_n_d1 <= '1'        when slot_first = '1' else not wr_held;
  we_n_d2 <= not wr_now when slot_first = '1' else '1';
  tri_d1  <= '1'        when slot_first = '1' else not wr_held;
  tri_d2  <= not wr_now when slot_first = '1' else not wr_held;

  pin_we_i : ODDR
    generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "SYNC")
    port map (Q => ram_we_n_o, C => clk_mem, CE => '1', D1 => we_n_d1, D2 => we_n_d2, R => '0', S => '0');

  g_data : for i in 0 to 15 generate
    pin_tri_i : ODDR
      generic map (DDR_CLK_EDGE => "SAME_EDGE", INIT => '1', SRTYPE => "SYNC")
      port map (Q => pad_tri(i), C => clk_mem, CE => '1', D1 => tri_d1, D2 => tri_d2, R => '0', S => '0');
    pad_i : IOBUF
      port map (IO => ram_data_io(i), I => pin_data(i), T => pad_tri(i), O => pad_in(i));
  end generate;

  ram_addr_o <= pin_addr;
  ram_oe_n_o <= pin_oe_n;
  ram_lb_n_o <= pin_lb_n;
  ram_ub_n_o <= pin_ub_n;
  ram_cs_n_o <= '0';                                      -- only device on the bus

  -- ===========================================================================
  -- clk_cap: read capture
  -- ===========================================================================
  -- The phase crosses on the falling clk_mem edge: 4.4 ns to get there and 7.2 ns on to
  -- clk_cap, instead of a direct path of 2.755 ns.
  p_half : process (clk_mem)
  begin
    if falling_edge(clk_mem) then
      phase_half <= phase;
    end if;
  end process;

  p_capture : process (clk_cap)
  begin
    if rising_edge(clk_cap) then
      -- phase_half = k at the clk_cap edge that follows Ek
      take_v <= '0';
      take_a <= '0';
      if phase_half = 0 then
        take_v <= '1';                                    -- E1 + 2.755 ns
      end if;
      if phase_half = 2 then
        take_a <= '1';                                    -- E3 + 2.755 ns
      end if;

      if take_v = '1' then
        vcap_pad   <= pad_in;
        vcap_upper <= vpipe_upper;
        vcap_wr    <= vpipe_wr;
        vcap_data  <= vpipe_data;
      end if;
      if take_a = '1' then
        acap_pad <= pad_in;
      end if;
    end if;
  end process;

  -- After a write the block RAM shows the written byte. One LUT per bit.
  v_rdata <= vcap_data             when vcap_wr = '1' else
             vcap_pad(15 downto 8) when vcap_upper = '1' else
             vcap_pad(7 downto 0);

end architecture;
