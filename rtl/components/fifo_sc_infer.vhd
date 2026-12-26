-- ============================================================================
-- fifo_sc_infer: single-clock show-ahead FIFO (replacement for Altera scfifo
-- with lpm_showahead="ON", overflow/underflow checking ON).
-- NEXT: written for the ZX Spectrum Next port (vendor neutral, infers
-- distributed/block RAM in Vivado).
-- ============================================================================
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity fifo_sc_infer is
  generic (
    G_WIDTH  : natural := 8;
    G_AWIDTH : natural := 8          -- depth = 2**G_AWIDTH
  );
  port (
    clock : in  std_logic;
    aclr  : in  std_logic := '0';
    data  : in  std_logic_vector(G_WIDTH-1 downto 0);
    rdreq : in  std_logic;
    wrreq : in  std_logic;
    empty : out std_logic;
    full  : out std_logic;
    q     : out std_logic_vector(G_WIDTH-1 downto 0);
    usedw : out std_logic_vector(G_AWIDTH-1 downto 0)
  );
end entity;

architecture rtl of fifo_sc_infer is
  type t_mem is array (0 to 2**G_AWIDTH-1) of std_logic_vector(G_WIDTH-1 downto 0);
  signal mem   : t_mem;
  signal wp, rp : unsigned(G_AWIDTH-1 downto 0) := (others => '0');
  signal cnt   : unsigned(G_AWIDTH downto 0) := (others => '0');
  signal do_wr, do_rd : std_logic;
  signal s_empty, s_full : std_logic;
begin
  s_empty <= '1' when cnt = 0 else '0';
  s_full  <= cnt(G_AWIDTH);
  do_wr   <= wrreq and not s_full;
  do_rd   <= rdreq and not s_empty;

  process (clock, aclr)
  begin
    if aclr = '1' then
      wp  <= (others => '0');
      rp  <= (others => '0');
      cnt <= (others => '0');
    elsif rising_edge(clock) then
      if do_wr = '1' then
        wp <= wp + 1;
      end if;
      if do_rd = '1' then
        rp <= rp + 1;
      end if;
      if do_wr = '1' and do_rd = '0' then
        cnt <= cnt + 1;
      elsif do_wr = '0' and do_rd = '1' then
        cnt <= cnt - 1;
      end if;
    end if;
  end process;

  -- memory write (no reset, so it maps to RAM)
  process (clock)
  begin
    if rising_edge(clock) then
      if do_wr = '1' then
        mem(to_integer(wp)) <= data;
      end if;
    end if;
  end process;

  -- show-ahead: head of queue visible asynchronously (distributed RAM)
  q     <= mem(to_integer(rp));
  empty <= s_empty;
  full  <= s_full;
  usedw <= std_logic_vector(cnt(G_AWIDTH-1 downto 0)) when s_full = '0' else (others => '1');
end architecture;
