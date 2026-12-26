-- SDHC card in SPI mode (mode 0) for simulation.
-- Commands: CMD0, 8, 13, 16, 17, 24, 55, 58, 59, ACMD41 (SD Physical Layer Simplified
-- Specification, chapter 7). Content comes from the raw image file G_IMG, read on demand up
-- to the highest sector used; sectors behind the end of the file, or all sectors if there is
-- no file, read as zero. Written sectors are kept in memory, the file is never changed.
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sd_card_model is
  generic (
    G_IMG        : string   := "";
    G_SECTORS    : positive := 2**22;      -- capacity: 2 GB in 512-byte sectors
    G_INIT_POLLS : natural  := 3;          -- ACMD41 answers "idle" this many times
    G_NCR        : natural  := 1;          -- FF bytes between a command and R1
    G_NAC        : natural  := 4;          -- FF bytes between R1 and the data token
    G_BUSY       : natural  := 6           -- busy bytes after a written block
  );
  port (
    cs_n_i  : in  std_logic;
    sclk_i  : in  std_logic;
    mosi_i  : in  std_logic;
    miso_o  : out std_logic := '1';
    reads_o : out natural   := 0            -- number of sectors read so far
  );
end entity;

architecture sim of sd_card_model is
  subtype t_byte is std_logic_vector(7 downto 0);
  type t_sector is array (0 to 511) of t_byte;
  type p_sector is access t_sector;
  type t_directory is array (natural range <>) of p_sector;
  type p_directory is access t_directory;
  type t_chars is file of character;

  function crc7(crc : std_logic_vector(6 downto 0); b : t_byte) return std_logic_vector is
    variable c  : std_logic_vector(6 downto 0) := crc;
    variable fb : std_logic;
  begin
    for i in 7 downto 0 loop
      fb := c(6) xor b(i);
      c  := c(5 downto 3) & (c(2) xor fb) & c(1 downto 0) & fb;    -- x^7 + x^3 + 1
    end loop;
    return c;
  end function;

  function crc16(crc : std_logic_vector(15 downto 0); b : t_byte) return std_logic_vector is
    variable c : std_logic_vector(15 downto 0) := crc;
  begin
    for i in 7 downto 0 loop
      if (c(15) xor b(i)) = '1' then
        c := (c(14 downto 0) & '0') xor x"1021";                   -- x^16 + x^12 + x^5 + 1
      else
        c := c(14 downto 0) & '0';
      end if;
    end loop;
    return c;
  end function;
begin

  p_card : process
    -- ---- storage
    constant C_CHUNK : positive := 1024;                -- directory growth, sectors
    file     img     : t_chars;
    variable img_open, img_tried : boolean := false;
    variable img_next : natural := 0;                   -- next sector to read from the file
    variable dir     : p_directory;
    variable grown   : p_directory;

    -- ---- answer queue
    type t_queue is array (0 to 1023) of t_byte;
    variable queue   : t_queue;
    variable q_len, q_pos : natural := 0;

    -- ---- protocol
    type t_mode is (COMMAND, WAIT_TOKEN, RECEIVE);
    variable mode    : t_mode := COMMAND;
    variable rx, tx  : t_byte := x"FF";
    variable bits    : natural range 0 to 8 := 0;
    variable frame   : std_logic_vector(47 downto 0);
    variable n_frame : natural := 0;
    variable wake    : natural := 0;                    -- clocks seen with CS high
    variable spi     : boolean := false;                -- CMD0 accepted
    variable idle    : std_logic := '1';
    variable polls   : natural := 0;
    variable app     : boolean := false;                -- CMD55 seen
    variable crc_on  : boolean := false;
    variable wr_lba  : natural := 0;
    variable wr_buf  : t_sector;
    variable wr_n    : natural := 0;
    variable wr_crc  : std_logic_vector(15 downto 0);
    variable n_reads : natural := 0;

    procedure need_dir(lba : natural) is
    begin
      if dir = null or lba > dir'high then
        grown := new t_directory(0 to ((lba / C_CHUNK) * 2 + 2) * C_CHUNK - 1);
        if dir /= null then
          grown(dir'range) := dir.all;
          deallocate(dir);
        end if;
        dir := grown;
      end if;
    end procedure;

    -- make sure the file has been read up to and including this sector
    procedure load(lba : natural) is
      variable st   : file_open_status;
      variable ch   : character;
      variable s    : t_sector;
      variable used : boolean;
    begin
      if not img_tried then
        img_tried := true;
        if G_IMG'length > 0 then
          file_open(st, img, G_IMG, read_mode);
          img_open := st = open_ok;
          assert img_open report "SD: cannot open " & G_IMG & ", the card is empty" severity warning;
        end if;
      end if;
      while img_open and img_next <= lba loop
        s    := (others => x"00");
        used := false;
        for i in 0 to 511 loop
          if endfile(img) then
            img_open := false;
            file_close(img);
            exit;
          end if;
          read(img, ch);
          if ch /= NUL then
            s(i) := std_logic_vector(to_unsigned(character'pos(ch), 8));
            used := true;
          end if;
        end loop;
        if used then                                    -- empty sectors take no memory
          need_dir(img_next);
          dir(img_next) := new t_sector'(s);
        end if;
        img_next := img_next + 1;
      end loop;
    end procedure;

    procedure put(b : t_byte; count : natural := 1) is
    begin
      for i in 1 to count loop
        queue(q_len) := b;
        q_len := q_len + 1;
      end loop;
    end procedure;

    procedure put_r1(err : t_byte := x"00") is
    begin
      put(x"FF", G_NCR);
      put(err(7 downto 1) & idle);
    end procedure;

    procedure put_sector(lba : natural) is
      variable s : t_sector := (others => x"00");
      variable c : std_logic_vector(15 downto 0) := (others => '0');
    begin
      load(lba);
      if dir /= null and lba <= dir'high and dir(lba) /= null then
        s := dir(lba).all;
      end if;
      put(x"FF", G_NAC);
      put(x"FE");
      for i in s'range loop
        put(s(i));
        c := crc16(c, s(i));
      end loop;
      put(c(15 downto 8));
      put(c(7 downto 0));
    end procedure;

    procedure store(lba : natural) is
    begin
      load(lba);
      need_dir(lba);
      if dir(lba) = null then
        dir(lba) := new t_sector;
      end if;
      dir(lba).all := wr_buf;
    end procedure;

    procedure execute is
      constant cmd  : natural := to_integer(unsigned(frame(45 downto 40)));
      constant arg  : std_logic_vector(31 downto 0) := frame(39 downto 8);
      variable crc  : std_logic_vector(6 downto 0) := (others => '0');
      variable acmd : boolean;
      variable ok   : boolean;                          -- sector number in range
    begin
      acmd := app;
      app  := false;
      q_len := 0;
      q_pos := 0;
      for i in 5 downto 1 loop
        crc := crc7(crc, frame(8 * i + 7 downto 8 * i));
      end loop;
      ok := unsigned(arg) < G_SECTORS;

      if not spi then
        -- still in SD bus mode: only CMD0 with a correct CRC selects SPI
        if cmd = 0 and frame(7 downto 0) = crc & '1' then
          assert wake >= 74 report "SD: fewer than 74 clocks with CS high before CMD0" severity warning;
          spi := true;
          put_r1;
        end if;
        return;
      end if;
      if (crc_on or cmd = 0 or cmd = 8) and frame(7 downto 0) /= crc & '1' then
        report "SD: wrong CRC7 in CMD" & integer'image(cmd) severity warning;
        put_r1(x"08");
        return;
      end if;

      if cmd = 0 then
        idle   := '1';
        polls  := 0;
        crc_on := false;
        put_r1;
      elsif cmd = 8 then
        put_r1;
        put(x"00", 2);
        put("0000" & arg(11 downto 8));                 -- voltage range accepted
        put(arg(7 downto 0));                           -- check pattern
      elsif cmd = 55 then
        app := true;
        put_r1;
      elsif acmd and cmd = 41 then
        if arg(30) = '1' then                           -- HCS: needed by a high capacity card
          if polls >= G_INIT_POLLS then idle := '0'; end if;
          polls := polls + 1;
        else
          report "SD: ACMD41 without HCS, an SDHC card stays idle" severity warning;
        end if;
        put_r1;
      elsif cmd = 58 then
        put_r1;
        if idle = '0' then put(x"C0"); else put(x"00"); end if;    -- power-up done, CCS
        put(x"FF"); put(x"80"); put(x"00");             -- 2.7 .. 3.6 V
      elsif cmd = 59 then
        crc_on := arg(0) = '1';
        put_r1;
      elsif idle = '1' then
        put_r1(x"04");                                  -- not allowed before the end of ACMD41
      elsif cmd = 13 then
        put_r1;
        put(x"00");
      elsif cmd = 16 then
        if unsigned(arg) = 512 then put_r1; else put_r1(x"40"); end if;
      elsif cmd = 17 then
        if ok then
          put_r1;
          put_sector(to_integer(unsigned(arg)));
          n_reads := n_reads + 1;
          reads_o <= n_reads;
        else
          put_r1(x"40");
        end if;
      elsif cmd = 24 then
        if ok then
          put_r1;
          wr_lba := to_integer(unsigned(arg));
          mode   := WAIT_TOKEN;
        else
          put_r1(x"40");
        end if;
      else
        report "SD: CMD" & integer'image(cmd) & " is not supported" severity note;
        put_r1(x"04");
      end if;
    end procedure;

    procedure take_byte(b : t_byte) is
    begin
      case mode is
        when COMMAND =>
          if n_frame = 0 and b(7 downto 6) /= "01" then
            null;                                       -- fill byte
          else
            frame   := frame(39 downto 0) & b;
            n_frame := n_frame + 1;
            if n_frame = 6 then
              n_frame := 0;
              execute;
            end if;
          end if;

        when WAIT_TOKEN =>
          if b = x"FE" and q_pos = q_len then
            mode   := RECEIVE;
            wr_n   := 0;
            wr_crc := (others => '0');
          end if;

        when RECEIVE =>
          if wr_n < 512 then
            wr_buf(wr_n) := b;
          end if;
          wr_crc := crc16(wr_crc, b);                   -- 0 after data and correct CRC
          wr_n   := wr_n + 1;
          if wr_n = 514 then
            mode  := COMMAND;
            q_len := 0;
            q_pos := 0;
            if crc_on and wr_crc /= x"0000" then
              report "SD: wrong CRC16 in a written block" severity warning;
              put(x"0B");
            else
              store(wr_lba);
              put(x"05");
              put(x"00", G_BUSY);
            end if;
          end if;
      end case;
    end procedure;

  begin
    wait on cs_n_i, sclk_i;

    if to_x01(cs_n_i) /= '0' then
      miso_o <= '1';                                    -- pull-up on the board
      if cs_n_i'event then                              -- deselected: drop the transfer
        q_len := 0; q_pos := 0;
        n_frame := 0;
        mode := COMMAND;
      end if;
      if rising_edge(sclk_i) then
        wake := wake + 1;
      end if;
      bits := 0;
      tx   := x"FF";

    elsif rising_edge(sclk_i) then
      rx   := rx(6 downto 0) & to_x01(mosi_i);
      bits := bits + 1;
      if bits = 8 then
        bits := 0;
        assert not is_x(rx) report "SD: undefined MOSI" severity warning;
        -- the answer to this byte starts with the next one
        take_byte(rx);
        if q_pos < q_len then
          tx    := queue(q_pos);
          q_pos := q_pos + 1;
        else
          tx := x"FF";
        end if;
      end if;

    elsif falling_edge(sclk_i) or cs_n_i'event then
      miso_o <= tx(7 - bits);
    end if;
  end process;
end architecture;
