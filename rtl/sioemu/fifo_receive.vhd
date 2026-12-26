-- NEXT: Altera scfifo replaced by vendor neutral fifo_sc_infer (256 words, show-ahead)
LIBRARY ieee;
USE ieee.std_logic_1164.all;

ENTITY fifo_receive IS
	PORT
	(
		clock		: IN STD_LOGIC ;
		data		: IN STD_LOGIC_VECTOR (14 DOWNTO 0);
		rdreq		: IN STD_LOGIC ;
		wrreq		: IN STD_LOGIC ;
		empty		: OUT STD_LOGIC ;
		full		: OUT STD_LOGIC ;
		q		: OUT STD_LOGIC_VECTOR (14 DOWNTO 0);
		usedw		: OUT STD_LOGIC_VECTOR (7 DOWNTO 0)
	);
END fifo_receive;

ARCHITECTURE SYN OF fifo_receive IS
BEGIN
	f : entity work.fifo_sc_infer
	generic map (G_WIDTH => 15, G_AWIDTH => 8)
	port map (clock => clock, data => data, rdreq => rdreq, wrreq => wrreq,
	          empty => empty, full => full, q => q, usedw => usedw);
END SYN;
