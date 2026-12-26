-- Test of sd_card_model: initialisation, errors, reads from an image file (written here),
-- behind its end, writes with and without CRC checking. CRC values are compared with
-- published ones (CMD0 95, CMD8 87, 512 x FF = 7FA1).
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_sd_card is
  generic (G_FILE : string := "build/tb_sd_card.tmp");
end entity;

architecture sim of tb_sd_card is
  signal cs_n, mosi, miso : std_logic := '1';
  signal sclk  : std_logic := '0';
  signal reads : natural;
  signal ready : boolean := false;
begin
  p_file : process
    type t_f is file of character;
    file f : t_f;
  begin
    file_open(f, G_FILE, write_mode);
    for i in 0 to 511 loop write(f, character'val(255)); end loop;          -- sector 0
    for i in 0 to 511 loop write(f, character'val(0)); end loop;            -- sector 1
    for i in 0 to 511 loop write(f, character'val((i * 5 + i / 256) mod 256)); end loop;
    for i in 0 to 99 loop write(f, character'val(16#A5#)); end loop;        -- partial sector 3
    file_close(f);
    ready <= true;
    wait;
  end process;

  dut : entity work.sd_card_model
    generic map (G_IMG => G_FILE)
    port map (cs_n_i => cs_n, sclk_i => sclk, mosi_i => mosi, miso_o => miso, reads_o => reads);

  process
    subtype t_byte is std_logic_vector(7 downto 0);
    variable b, r : t_byte;
    variable e : natural := 0;
    variable crc : std_logic_vector(15 downto 0);

    procedure check(ok : boolean; txt : string) is
    begin
      if not ok then report txt severity error; e := e + 1; end if;
    end procedure;

    procedure xfer(tx : t_byte; rx : out t_byte) is
    begin
      for i in 7 downto 0 loop
        mosi <= tx(i);
        wait for 35 ns;
        sclk <= '1';
        rx(i) := miso;
        wait for 35 ns;
        sclk <= '0';
      end loop;
    end procedure;

    procedure command(c : natural; arg : std_logic_vector(31 downto 0); crc : t_byte; r1 : out t_byte) is
      variable x : t_byte;
      variable m : std_logic_vector(46 downto 0);
      variable c7 : t_byte := crc;
    begin
      if crc = x"00" then                               -- calculate it: polynomial division
        m := "01" & std_logic_vector(to_unsigned(c, 6)) & arg & "0000000";
        for i in 46 downto 7 loop
          if m(i) = '1' then m(i downto i - 7) := m(i downto i - 7) xor "10001001"; end if;
        end loop;
        c7 := m(6 downto 0) & '1';
      end if;
      cs_n <= '1'; xfer(x"FF", x); cs_n <= '0'; xfer(x"FF", x);
      xfer("01" & std_logic_vector(to_unsigned(c, 6)), x);
      for i in 3 downto 0 loop xfer(arg(8 * i + 7 downto 8 * i), x); end loop;
      xfer(c7, x);
      for i in 0 to 8 loop
        xfer(x"FF", x);
        exit when x(7) = '0';
      end loop;
      r1 := x;
    end procedure;

    procedure read_sector(lba : natural; kind : natural; want_crc : std_logic_vector(15 downto 0); use_crc : boolean) is
      variable x, y : t_byte;
      variable want : natural;
    begin
      command(17, std_logic_vector(to_unsigned(lba, 32)), x"FF", x);
      check(x = x"00", "CMD17 R1 " & to_hstring(x));
      for i in 0 to 20 loop xfer(x"FF", x); exit when x /= x"FF"; end loop;
      check(x = x"FE", "data token " & to_hstring(x));
      for i in 0 to 511 loop
        xfer(x"FF", x);
        case kind is
          when 0      => want := 255;
          when 1      => want := 0;
          when 2      => want := (i * 5 + i / 256) mod 256;
          when 3      => if i < 100 then want := 16#A5#; else want := 0; end if;
          when others => want := (i * 3 + 7) mod 256;
        end case;
        check(to_integer(unsigned(x)) = want, "sector " & integer'image(lba) & " byte " & integer'image(i));
      end loop;
      xfer(x"FF", x); xfer(x"FF", y);
      if use_crc then check(x & y = want_crc, "CRC16 " & to_hstring(x & y)); end if;
      xfer(x"FF", x);
      check(x = x"FF", "bus not idle after the block");
    end procedure;

    procedure write_sector(lba : natural; crc : std_logic_vector(15 downto 0); resp : out t_byte) is
      -- the command CRC is always valid here
      variable x : t_byte;
    begin
      command(24, std_logic_vector(to_unsigned(lba, 32)), x"00", x);
      check(x = x"00", "CMD24 R1 " & to_hstring(x));
      xfer(x"FF", x);
      xfer(x"FE", x);
      for i in 0 to 511 loop xfer(std_logic_vector(to_unsigned((i * 3 + 7) mod 256, 8)), x); end loop;
      xfer(crc(15 downto 8), x);
      xfer(crc(7 downto 0), x);
      xfer(x"FF", x);
      resp := x;
      if x(4 downto 0) = "00101" then
        xfer(x"FF", x);
        check(x = x"00", "no busy after a write");
      end if;
      for i in 0 to 50 loop exit when x = x"FF"; xfer(x"FF", x); end loop;
      check(x = x"FF", "busy does not end");
    end procedure;
  begin
    if not ready then wait until ready; end if;
    for i in 1 to 10 loop xfer(x"FF", b); end loop;
    command(0, x"00000000", x"94", r);  check(r = x"FF", "CMD0 with a bad CRC was accepted");
    command(0, x"00000000", x"95", r);  check(r = x"01", "CMD0 R1");
    command(8, x"000001AA", x"86", r);  check(r = x"09", "CMD8 with a bad CRC, R1 " & to_hstring(r));
    command(8, x"000001AA", x"87", r);  check(r = x"01", "CMD8 R1");
    xfer(x"FF", b); check(b = x"00", "R7.0");
    xfer(x"FF", b); check(b = x"00", "R7.1");
    xfer(x"FF", b); check(b = x"01", "R7.2");
    xfer(x"FF", b); check(b = x"AA", "R7.3");
    command(17, x"00000000", x"FF", r); check(r = x"05", "CMD17 while idle");
    for i in 0 to 20 loop
      command(55, x"00000000", x"FF", r); check(r = x"01", "CMD55 R1");
      command(41, x"40000000", x"FF", r);
      exit when r = x"00";
      check(r = x"01", "ACMD41 R1");
    end loop;
    check(r = x"00", "initialisation");
    command(41, x"40000000", x"FF", r); check(r = x"04", "CMD41 without CMD55");
    command(58, x"00000000", x"FF", r); check(r = x"00", "CMD58 R1");
    xfer(x"FF", b); check(b = x"C0", "OCR");
    command(16, x"00000200", x"FF", r); check(r = x"00", "CMD16 R1");
    read_sector(2, 2, x"0000", false);
    read_sector(0, 0, x"7FA1", true);
    read_sector(1, 1, x"0000", true);
    read_sector(3, 3, x"0000", false);
    read_sector(5000, 1, x"0000", true);
    check(reads = 5, "read counter");
    command(17, x"FFFFFFFF", x"FF", r); check(r = x"40", "sector out of range");
    write_sector(2, x"FFFF", b);        check(b(4 downto 0) = "00101", "write");
    read_sector(2, 4, x"0000", false);
    read_sector(0, 0, x"7FA1", true);
    write_sector(70000, x"FFFF", b);    check(b(4 downto 0) = "00101", "write behind the file");
    read_sector(70000, 4, x"0000", false);
    -- CRC checking switched on: CRC calculated here bit by bit
    command(59, x"00000001", x"FF", r); check(r = x"00", "CMD59 R1");
    crc := (others => '0');
    for i in 0 to 511 loop
      crc := crc xor (std_logic_vector(to_unsigned((i * 3 + 7) mod 256, 8)) & x"00");
      for k in 1 to 8 loop
        if crc(15) = '1' then crc := (crc(14 downto 0) & '0') xor x"1021"; else crc := crc(14 downto 0) & '0'; end if;
      end loop;
    end loop;
    command(24, x"00000009", x"FF", r); check(r = x"08", "command CRC not checked");
    write_sector(9, crc, b);            check(b(4 downto 0) = "00101", "good CRC16 refused");
    write_sector(10, crc xor x"0100", b); check(b(4 downto 0) = "01011", "bad CRC16 accepted");
    command(0, x"00000000", x"95", r);  check(r = x"01", "second CMD0");
    if e = 0 then report "TB_SD_CARD: PASS"; else report "TB_SD_CARD: FAIL" severity failure; end if;
    std.env.finish;
  end process;
end architecture;
