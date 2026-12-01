-- STOPWATCH_DEMO_TOP.vhd
-- ECE 2031 Final Project
-- DE10-Standard top level using the Lab 8 SCOMP and I/O modules.

LIBRARY IEEE;

USE IEEE.STD_LOGIC_1164.ALL;


ENTITY STOPWATCH_DEMO_TOP IS
  PORT(
    clock_50 : IN  STD_LOGIC;
    KEY0     : IN  STD_LOGIC;                         -- system reset (active low)
    KEY1     : IN  STD_LOGIC;                         -- event button (active low)
    SW       : IN  STD_LOGIC_VECTOR(9 DOWNTO 0);
    LEDR     : OUT STD_LOGIC_VECTOR(9 DOWNTO 0);
    HEX0     : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
    HEX1     : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
    HEX2     : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
    HEX3     : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
    HEX4     : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
    HEX5     : OUT STD_LOGIC_VECTOR(6 DOWNTO 0)
  );
END STOPWATCH_DEMO_TOP;


ARCHITECTURE a OF STOPWATCH_DEMO_TOP IS

  -- These two Lab 8 blocks come from a PLL IP library and a BDF.
  COMPONENT PLL_main IS
    PORT(
      refclk   : IN  STD_LOGIC;
      rst      : IN  STD_LOGIC;
      outclk_0 : OUT STD_LOGIC;
      locked   : OUT STD_LOGIC
    );
  END COMPONENT;

  COMPONENT HEX_DISP_6 IS
    PORT(
      RESETN   : IN  STD_LOGIC;
      IO_ADDR  : IN  STD_LOGIC_VECTOR(10 DOWNTO 0);
      IO_WRITE : IN  STD_LOGIC;
      IO_DATA  : IN  STD_LOGIC_VECTOR(15 DOWNTO 0);
      segments : OUT STD_LOGIC_VECTOR(41 DOWNTO 0)
    );
  END COMPONENT;

  SIGNAL clock_10MHz : STD_LOGIC;
  SIGNAL clock_10Hz  : STD_LOGIC;
  SIGNAL resetn      : STD_LOGIC;
  SIGNAL io_read     : STD_LOGIC;
  SIGNAL io_write    : STD_LOGIC;
  SIGNAL io_addr     : STD_LOGIC_VECTOR(10 DOWNTO 0);
  SIGNAL io_data     : STD_LOGIC_VECTOR(15 DOWNTO 0);
  SIGNAL stop_cs     : STD_LOGIC;
  SIGNAL switch_data : STD_LOGIC_VECTOR(15 DOWNTO 0);
  SIGNAL led_data    : STD_LOGIC_VECTOR(15 DOWNTO 0);
  SIGNAL segments    : STD_LOGIC_VECTOR(41 DOWNTO 0);

BEGIN

  -- Same clocks and reset as Lab 8. The stopwatch uses the raw 50 MHz.
  clocks : PLL_main
    PORT MAP (refclk => clock_50, rst => NOT KEY0,
              outclk_0 => clock_10MHz, locked => resetn);

  slow_clocks : ENTITY WORK.clk_div
    PORT MAP (clock_10MHz => clock_10MHz, clock_10Hz => clock_10Hz,
              clock_100kHz => OPEN, clock_10kHz => OPEN, clock_100Hz => OPEN,
              clock_32Hz => OPEN, clock_4Hz => OPEN);

  cpu : ENTITY WORK.SCOMP
    PORT MAP (clock => clock_10MHz, resetn => resetn, IO_READ => io_read,
              IO_WRITE => io_write, IO_ADDR => io_addr, IO_DATA => io_data,
              dbg_FETCH => OPEN, dbg_AC => OPEN, dbg_PC => OPEN,
              dbg_NMA => OPEN, dbg_MD => OPEN, dbg_IR => OPEN);

  -- One CS pulse per SCOMP IN/OUT at 0x70-0x7F. Invert KEY1 for BTN.
  stop_cs <= (io_read OR io_write) WHEN io_addr(10 DOWNTO 4) = "0000111"
             ELSE '0';

  stopwatch : ENTITY WORK.STOPWATCH_PERIPH
    PORT MAP (CLOCK => clock_50, RESETN => resetn, CS => stop_cs,
              IO_WRITE => io_write, IO_ADDR => io_addr(3 DOWNTO 0),
              IO_DATA => io_data, BTN => NOT KEY1);

  switch_data <= "000000" & SW;
  LEDR <= led_data(9 DOWNTO 0);

  switches : ENTITY WORK.DIG_IN
    PORT MAP (IO_ADDR => io_addr, IO_READ => io_read,
              EXT_WIRES => switch_data, IO_DATA => io_data);

  leds : ENTITY WORK.DIG_OUT
    PORT MAP (RESETN => resetn, IO_ADDR => io_addr, IO_WRITE => io_write,
              IO_DATA => io_data, EXT_WIRES => led_data);

  board_timer : ENTITY WORK.TIMER
    PORT MAP (CLOCK => clock_10Hz, RESETN => resetn, IO_ADDR => io_addr,
              IO_READ => io_read, IO_WRITE => io_write, IO_DATA => io_data);

  displays : HEX_DISP_6
    PORT MAP (RESETN => resetn, IO_ADDR => io_addr, IO_WRITE => io_write,
              IO_DATA => io_data, segments => segments);

  HEX0 <= segments(6 DOWNTO 0);
  HEX1 <= segments(13 DOWNTO 7);
  HEX2 <= segments(20 DOWNTO 14);
  HEX3 <= segments(27 DOWNTO 21);
  HEX4 <= segments(34 DOWNTO 28);
  HEX5 <= segments(41 DOWNTO 35);

END a;
