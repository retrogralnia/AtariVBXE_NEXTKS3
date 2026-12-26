-- ============================================================================
-- Behavioural model of IS61WV204816BLL-10 (2M x 16 async SRAM) with timing
-- checks (tAA, tOHA, tPWE, tSD, tAW, tHA). Simulation only.
-- G_TPD: board + FPGA output delay applied to all inputs of the chip.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity is61wv204816_model is
  generic (
    G_TPD  : time := 5.0 ns;    -- FPGA clock-to-pad + trace (inputs of the SRAM)
    G_TBACK: time := 1.0 ns;    -- trace back to the FPGA
    G_TAA  : time := 10 ns;
    G_TOHA : time := 2.5 ns;
    G_TPWE : time := 8 ns;
    G_TSD  : time := 6 ns;
    G_INIT : string := "";       -- optional raw file loaded at byte address G_INIT_ADDR (simulation speed-up)
    G_INIT_ADDR : natural := 0
  );
  port (
    addr : in    std_logic_vector(20 downto 0);
    dq   : inout std_logic_vector(15 downto 0);
    cs_n : in    std_logic;
    oe_n : in    std_logic;
    we_n : in    std_logic;
    lb_n : in    std_logic;
    ub_n : in    std_logic;
    errors : out natural
  );
end entity;

architecture sim of is61wv204816_model is
  type t_mem is array (0 to 2**21-1) of std_logic_vector(15 downto 0);
  signal a_d   : std_logic_vector(20 downto 0);
  signal oe_d, we_d, lb_d, ub_d, cs_d : std_logic;
  signal dq_in_d : std_logic_vector(15 downto 0);
  signal drive   : std_logic_vector(15 downto 0) := (others => 'Z');
  signal err     : natural := 0;
begin
  a_d  <= transport addr after G_TPD;
  oe_d <= transport oe_n after G_TPD;
  we_d <= transport we_n after G_TPD;
  lb_d <= transport lb_n after G_TPD;
  ub_d <= transport ub_n after G_TPD;
  cs_d <= transport cs_n after G_TPD;
  dq_in_d <= transport dq after G_TPD;   -- data written by the FPGA arrives delayed
  errors <= err;

  process
    variable mem      : t_mem := (others => (others => '0'));
    variable t_we_f   : time := 0 ns;
    variable t_addr   : time := 0 ns;
    variable t_data   : time := 0 ns;
    variable a_at_wef : std_logic_vector(20 downto 0);
    variable v        : std_logic_vector(15 downto 0);
    variable e        : natural := 0;
    type cfile is file of character;
    file fi           : cfile;
    variable fst      : file_open_status;
    variable ch       : character;
    variable ba       : natural;
    variable loaded   : boolean := false;
  begin
    if not loaded then
      loaded := true;
      if G_INIT'length > 0 then
        file_open(fst, fi, G_INIT, read_mode);
        if fst = open_ok then
          ba := G_INIT_ADDR;
          while not endfile(fi) loop
            read(fi, ch);
            v := mem(ba / 2);
            if ba mod 2 = 0 then
              v(7 downto 0) := std_logic_vector(to_unsigned(character'pos(ch), 8));
            else
              v(15 downto 8) := std_logic_vector(to_unsigned(character'pos(ch), 8));
            end if;
            mem(ba / 2) := v;
            ba := ba + 1;
          end loop;
          file_close(fi);
          report "SRAM: " & integer'image(ba - G_INIT_ADDR) & " bytes preloaded from " & G_INIT;
        else
          report "SRAM: cannot open " & G_INIT severity warning;
        end if;
      end if;
    end if;
    wait on a_d, oe_d, we_d, lb_d, ub_d, cs_d, dq_in_d, oe_n;
    -- output disable measured from the FPGA pin: the FPGA drives its data
    -- with the same clock-to-pad delay, so in this model (FPGA outputs
    -- without delay) the release has to be scheduled from the undelayed OE.
    if oe_n'event and oe_n = '1' then
      drive <= transport (others => 'Z') after 3.5 ns;
    end if;
    if a_d'event then t_addr := now; end if;
    if dq_in_d'event then t_data := now; end if;

    -- write cycle (WE controlled)
    if we_d'event and we_d = '0' and cs_d = '0' then
      t_we_f := now; a_at_wef := a_d;
    end if;
    if we_d'event and we_d = '1' and we_d'last_value = '0' and cs_d = '0' then
      if now - t_we_f < G_TPWE then
        report "SRAM: WE pulse too short " & time'image(now - t_we_f) severity error; e := e + 1;
      end if;
      if a_d /= a_at_wef or t_addr > t_we_f then
        report "SRAM: address changed during WE low" severity error; e := e + 1;
      end if;
      if now - t_data < G_TSD then
        report "SRAM: data setup to WE high too short " & time'image(now - t_data) severity error; e := e + 1;
      end if;
      v := mem(to_integer(unsigned(a_d)));
      if lb_d = '0' then v(7 downto 0)  := dq_in_d(7 downto 0);  end if;
      if ub_d = '0' then v(15 downto 8) := dq_in_d(15 downto 8); end if;
      mem(to_integer(unsigned(a_d))) := v;
    end if;
    -- address change during WE low = error (tHA / tSA)
    if a_d'event and we_d = '0' and cs_d = '0' then
      report "SRAM: address change while WE low" severity error; e := e + 1;
    end if;
    err <= e;

    -- read output (only on address/control changes)
    if not (a_d'event or oe_d'event or we_d'event or lb_d'event or ub_d'event or cs_d'event) then
      null;
    elsif cs_d = '0' and oe_d = '0' and we_d = '1' then
      v := mem(to_integer(unsigned(a_d)));
      if lb_d = '1' then v(7 downto 0)  := (others => 'Z'); end if;
      if ub_d = '1' then v(15 downto 8) := (others => 'Z'); end if;
      drive <= transport (others => 'X') after G_TOHA + G_TBACK;
      drive <= transport v after G_TAA + G_TBACK;
    else
      drive <= transport (others => 'Z') after 2 ns + G_TBACK;
    end if;
  end process;

  dq <= drive;
end architecture;
