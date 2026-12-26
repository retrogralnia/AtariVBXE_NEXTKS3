-- ============================================================================
-- NEXT: vendor neutral replacement for the MiSTer altsyncram wrappers
-- (spram, spram_sz, dpram, dpram_dif). Same entity names and ports, so the
-- Atari core sources stay unchanged. Initial contents come from a .mem file
-- (one binary word per line, see tools/mif2mem.py); a file name ending in
-- ".mif" is mapped to the matching ".mem" automatically.
-- Read behaviour as in the original: address registered, output unregistered
-- (BRAM with one clock latency), new data on read-during-write.
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;

package bram_pkg is
  function mem_file_name(f : string) return string;
end package;

package body bram_pkg is
  function mem_file_name(f : string) return string is
    variable r : string(1 to f'length) := f;
  begin
    if f'length > 4 and r(f'length-3 to f'length) = ".mif" then
      r(f'length-3 to f'length) := ".mem";
    end if;
    return r;
  end function;
end package body;

--------------------------------------------------------------
-- Single port RAM with specific size
--------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.bram_pkg.all;

entity spram_sz is
  generic (
    addr_width    : integer := 8;
    data_width    : integer := 8;
    numwords      : integer := 2**8;
    mem_init_file : string := " ";
    mem_depth     : integer := 8192;
    mem_name      : string := "MEM"
  );
  port (
    clock   : in  std_logic;
    address : in  std_logic_vector(addr_width-1 downto 0);
    data    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
    enable  : in  std_logic := '1';
    wren    : in  std_logic := '0';
    q       : out std_logic_vector(data_width-1 downto 0);
    cs      : in  std_logic := '1'
  );
end entity;

architecture rtl of spram_sz is
  type t_mem is array (0 to numwords-1) of std_logic_vector(data_width-1 downto 0);

  impure function init_mem return t_mem is
    file     fh  : text;
    variable l   : line;
    variable bv  : bit_vector(data_width-1 downto 0);
    variable m   : t_mem := (others => (others => '0'));
    variable st  : file_open_status;
  begin
    if mem_init_file'length > 1 then
      file_open(st, fh, mem_file_name(mem_init_file), read_mode);
      if st = open_ok then
        for i in 0 to numwords-1 loop
          exit when endfile(fh);
          readline(fh, l);
          read(l, bv);
          m(i) := to_stdlogicvector(bv);
        end loop;
        file_close(fh);
      end if;
    end if;
    return m;
  end function;

  signal mem    : t_mem := init_mem;
  signal addr_r : std_logic_vector(addr_width-1 downto 0) := (others => '0');
  signal q0     : std_logic_vector(data_width-1 downto 0);
begin
  process (clock)
  begin
    if rising_edge(clock) then
      if enable = '1' then
        if wren = '1' and cs = '1' then
          mem(to_integer(unsigned(address)) mod numwords) <= data;
        end if;
        addr_r <= address;
      end if;
    end if;
  end process;
  q0 <= mem(to_integer(unsigned(addr_r)) mod numwords);
  q  <= q0 when cs = '1' else (others => '1');
end architecture;

--------------------------------------------------------------
-- Single port RAM
--------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;

entity spram is
  generic (
    addr_width    : integer := 8;
    data_width    : integer := 8;
    mem_init_file : string := " ";
    mem_depth     : integer := 8192;
    mem_name      : string := "MEM"
  );
  port (
    clock   : in  std_logic;
    address : in  std_logic_vector(addr_width-1 downto 0);
    data    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
    enable  : in  std_logic := '1';
    wren    : in  std_logic := '0';
    q       : out std_logic_vector(data_width-1 downto 0);
    cs      : in  std_logic := '1'
  );
end entity;

architecture rtl of spram is
begin
  ram : entity work.spram_sz
    generic map (addr_width, data_width, 2**addr_width, mem_init_file, mem_depth, mem_name)
    port map (clock, address, data, enable, wren, q, cs);
end architecture;

--------------------------------------------------------------
-- True dual port RAM, same width on both ports, one clock
--------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.bram_pkg.all;

entity dpram is
  generic (
    addr_width    : integer := 8;
    data_width    : integer := 8;
    mem_init_file : string := " "
  );
  port (
    clock     : in  std_logic;
    address_a : in  std_logic_vector(addr_width-1 downto 0);
    data_a    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
    enable_a  : in  std_logic := '1';
    wren_a    : in  std_logic := '0';
    q_a       : out std_logic_vector(data_width-1 downto 0);
    cs_a      : in  std_logic := '1';
    address_b : in  std_logic_vector(addr_width-1 downto 0) := (others => '0');
    data_b    : in  std_logic_vector(data_width-1 downto 0) := (others => '0');
    enable_b  : in  std_logic := '1';
    wren_b    : in  std_logic := '0';
    q_b       : out std_logic_vector(data_width-1 downto 0);
    cs_b      : in  std_logic := '1'
  );
end entity;

architecture rtl of dpram is
  type t_mem is array (0 to 2**addr_width-1) of std_logic_vector(data_width-1 downto 0);

  impure function init_mem return t_mem is
    file     fh  : text;
    variable l   : line;
    variable bv  : bit_vector(data_width-1 downto 0);
    variable m   : t_mem := (others => (others => '0'));
    variable st  : file_open_status;
  begin
    if mem_init_file'length > 1 then
      file_open(st, fh, mem_file_name(mem_init_file), read_mode);
      if st = open_ok then
        for i in 0 to 2**addr_width-1 loop
          exit when endfile(fh);
          readline(fh, l);
          read(l, bv);
          m(i) := to_stdlogicvector(bv);
        end loop;
        file_close(fh);
      else
        report "dpram: init file not found: " & mem_file_name(mem_init_file) severity warning;
      end if;
    end if;
    return m;
  end function;

  shared variable mem : t_mem := init_mem;
  signal qa, qb : std_logic_vector(data_width-1 downto 0) := (others => '0');
begin
  -- port A (write-first)
  process (clock)
  begin
    if rising_edge(clock) then
      if enable_a = '1' then
        if wren_a = '1' and cs_a = '1' then
          mem(to_integer(unsigned(address_a))) := data_a;
        end if;
        qa <= mem(to_integer(unsigned(address_a)));
      end if;
    end if;
  end process;

  -- port B (write-first)
  process (clock)
  begin
    if rising_edge(clock) then
      if enable_b = '1' then
        if wren_b = '1' and cs_b = '1' then
          mem(to_integer(unsigned(address_b))) := data_b;
        end if;
        qb <= mem(to_integer(unsigned(address_b)));
      end if;
    end if;
  end process;

  q_a <= qa when cs_a = '1' else (others => '1');
  q_b <= qb when cs_b = '1' else (others => '1');
end architecture;

--------------------------------------------------------------
-- Dual port RAM, different port widths (only used by VBXE map
-- buffer when atmap_bram=true; the Next build uses atmap_bram=false).
-- Implemented as a narrow memory with a wide read/write on port B
-- (port B width must be 2**k times port A width).
--------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity dpram_dif is
  generic (
    addr_width_a  : integer := 8;
    data_width_a  : integer := 8;
    addr_width_b  : integer := 8;
    data_width_b  : integer := 8;
    mem_init_file : string := " "
  );
  port (
    clock     : in  std_logic;
    address_a : in  std_logic_vector(addr_width_a-1 downto 0);
    data_a    : in  std_logic_vector(data_width_a-1 downto 0) := (others => '0');
    enable_a  : in  std_logic := '1';
    wren_a    : in  std_logic := '0';
    q_a       : out std_logic_vector(data_width_a-1 downto 0);
    cs_a      : in  std_logic := '1';
    address_b : in  std_logic_vector(addr_width_b-1 downto 0) := (others => '0');
    data_b    : in  std_logic_vector(data_width_b-1 downto 0) := (others => '0');
    enable_b  : in  std_logic := '1';
    wren_b    : in  std_logic := '0';
    q_b       : out std_logic_vector(data_width_b-1 downto 0);
    cs_b      : in  std_logic := '1'
  );
end entity;

architecture rtl of dpram_dif is
  constant RATIO : integer := data_width_b / data_width_a;
  type t_mem is array (0 to 2**addr_width_a-1) of std_logic_vector(data_width_a-1 downto 0);
  signal mem : t_mem := (others => (others => '0'));
  signal ra  : std_logic_vector(addr_width_a-1 downto 0) := (others => '0');
  signal rb  : std_logic_vector(addr_width_b-1 downto 0) := (others => '0');
begin
  process (clock)
  begin
    if rising_edge(clock) then
      if enable_a = '1' then
        if wren_a = '1' and cs_a = '1' then
          mem(to_integer(unsigned(address_a))) <= data_a;
        end if;
        ra <= address_a;
      end if;
      if enable_b = '1' then
        if wren_b = '1' and cs_b = '1' then
          for i in 0 to RATIO-1 loop
            mem(to_integer(unsigned(address_b)) * RATIO + i) <= data_b((i+1)*data_width_a-1 downto i*data_width_a);
          end loop;
        end if;
        rb <= address_b;
      end if;
    end if;
  end process;

  q_a <= mem(to_integer(unsigned(ra))) when cs_a = '1' else (others => '1');
  gen_b : for i in 0 to RATIO-1 generate
    q_b((i+1)*data_width_a-1 downto i*data_width_a) <=
      mem(to_integer(unsigned(rb)) * RATIO + i) when cs_b = '1' else (others => '1');
  end generate;
end architecture;
