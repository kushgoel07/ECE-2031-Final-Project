LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.NUMERIC_STD.ALL;
USE STD.ENV.ALL;

ENTITY STOPWATCH_PERIPH_TB IS
END STOPWATCH_PERIPH_TB;

ARCHITECTURE test OF STOPWATCH_PERIPH_TB IS
  SUBTYPE WORD IS STD_LOGIC_VECTOR(15 DOWNTO 0);
  SUBTYPE ADDRESS IS STD_LOGIC_VECTOR(3 DOWNTO 0);
  CONSTANT CLOCK_PERIOD : TIME := 20 ns;
  CONSTANT CLOCKS_PER_MS : POSITIVE := 10;
  CONSTANT HIGH_Z : WORD := (OTHERS => 'Z');
  CONSTANT CTRL       : ADDRESS := x"0";
  CONSTANT ELAPSED    : ADDRESS := x"1";
  CONSTANT LAP        : ADDRESS := x"2";
  CONSTANT STATUS     : ADDRESS := x"3";
  CONSTANT EVT_CTRL   : ADDRESS := x"4";
  CONSTANT EVT_READ   : ADDRESS := x"5";
  CONSTANT EVT_STATUS : ADDRESS := x"6";
  TYPE PERIODS IS ARRAY (0 TO 3) OF POSITIVE;
  CONSTANT RESOLUTION_PERIODS : PERIODS := (10, 100, 1000, 10000);
  SIGNAL clock    : STD_LOGIC := '0';
  SIGNAL resetn   : STD_LOGIC := '0';
  SIGNAL cs       : STD_LOGIC := '0';
  SIGNAL io_write : STD_LOGIC := '0';
  SIGNAL io_addr  : ADDRESS := x"0";
  SIGNAL io_data  : WORD;
  SIGNAL cpu_data : WORD := HIGH_Z;
  SIGNAL btn      : STD_LOGIC := '0';
BEGIN
  clock <= NOT clock AFTER CLOCK_PERIOD / 2;
  io_data <= cpu_data;

  dut : ENTITY WORK.STOPWATCH_PERIPH
    GENERIC MAP (CLOCKS_PER_MS => CLOCKS_PER_MS)
    PORT MAP (clock, resetn, cs, io_write, io_addr, io_data, btn);

  stimulus : PROCESS
    VARIABLE epoch : TIME;
    VARIABLE paused_time : WORD;

    FUNCTION value_of (value : NATURAL) RETURN WORD IS
    BEGIN
      RETURN STD_LOGIC_VECTOR(TO_UNSIGNED(value, WORD'LENGTH));
    END FUNCTION;

    PROCEDURE cycles (count : NATURAL) IS
    BEGIN
      FOR i IN 1 TO count LOOP
        WAIT UNTIL FALLING_EDGE(clock);
      END LOOP;
    END PROCEDURE;

    PROCEDURE at_cycle (target : NATURAL) IS
      CONSTANT current : NATURAL := (NOW - epoch) / CLOCK_PERIOD;
    BEGIN
      ASSERT NOW = epoch + current * CLOCK_PERIOD AND target >= current
        REPORT "Invalid test cycle alignment" SEVERITY FAILURE;
      cycles(target - current);
    END PROCEDURE;

    PROCEDURE reset_device IS
    BEGIN
      resetn <= '0';
      btn <= '0';
      cycles(2);
      ASSERT io_data = HIGH_Z REPORT "Bus driven during reset" SEVERITY FAILURE;
      resetn <= '1';
      epoch := NOW;
    END PROCEDURE;

    PROCEDURE begin_access (addr : ADDRESS; direction : STD_LOGIC;
                            value : WORD := HIGH_Z) IS
    BEGIN
      io_addr <= addr;
      io_write <= direction;
      cpu_data <= value;
      WAIT FOR 1 ns;
      cs <= '1';
      cycles(4);
    END PROCEDURE;

    PROCEDURE end_access IS
    BEGIN
      cs <= '0';
      cpu_data <= HIGH_Z;
      cycles(1);
      ASSERT io_data = HIGH_Z REPORT "DUT did not release the bus" SEVERITY FAILURE;
    END PROCEDURE;

    PROCEDURE write_reg (addr : ADDRESS; value : WORD) IS
    BEGIN
      begin_access(addr, '1', value);
      ASSERT io_data = value REPORT "DUT drove the bus during a write" SEVERITY FAILURE;
      end_access;
    END PROCEDURE;

    PROCEDURE check_data (expected : WORD) IS
    BEGIN
      ASSERT io_data = expected
        REPORT "Address 0x7" & TO_HSTRING(io_addr) & ": expected 0x" &
               TO_HSTRING(expected) & ", got 0x" & TO_HSTRING(io_data)
        SEVERITY FAILURE;
    END PROCEDURE;

    PROCEDURE expect_read (addr : ADDRESS; expected : WORD) IS
    BEGIN
      begin_access(addr, '0');
      check_data(expected);
      end_access;
    END PROCEDURE;
  BEGIN
    reset_device;
    expect_read(CTRL, x"0000");
    expect_read(ELAPSED, x"0000");
    expect_read(LAP, x"0000");
    expect_read(STATUS, x"0000");
    expect_read(EVT_CTRL, x"0000");
    expect_read(EVT_READ, x"0000");
    expect_read(EVT_STATUS, x"0000");
    expect_read(x"F", x"0000");

    FOR res IN RESOLUTION_PERIODS'RANGE LOOP
      reset_device;
      write_reg(CTRL, value_of(16 * res + 3));
      at_cycle(RESOLUTION_PERIODS(res));
      -- The synchronized read lands on the first tick. Its pre-tick
      -- snapshot must remain stable even while the stopwatch advances.
      begin_access(ELAPSED, '0');
      check_data(x"0000");
      cycles(2);
      check_data(x"0000");
      end_access;
      expect_read(ELAPSED, x"0001");
    END LOOP;

    reset_device;
    write_reg(CTRL, x"0011");
    at_cycle(50);
    write_reg(CTRL, x"0010");
    at_cycle(250);
    expect_read(CTRL, x"0010");
    expect_read(ELAPSED, x"0000");
    at_cycle(300);
    write_reg(CTRL, x"0011");
    at_cycle(350);
    expect_read(ELAPSED, x"0000");
    expect_read(ELAPSED, x"0001");
    write_reg(CTRL, x"0020");
    expect_read(ELAPSED, x"0001");
    expect_read(CTRL, x"0020");
    write_reg(CTRL, x"0022");
    expect_read(CTRL, x"0020");
    expect_read(ELAPSED, x"0000");

    reset_device;
    write_reg(CTRL, x"0003");
    FOR i IN 0 TO 8 LOOP
      at_cycle(10 + 10 * i);
      write_reg(LAP, x"A5A5");
    END LOOP;
    expect_read(STATUS, x"00B8");
    write_reg(CTRL, x"0000");
    FOR i IN 0 TO 3 LOOP
      expect_read(LAP, value_of(i));
    END LOOP;
    expect_read(STATUS, x"0024");
    begin_access(ELAPSED, '0');
    paused_time := io_data;
    end_access;
    FOR i IN 1 TO 4 LOOP
      write_reg(LAP, x"0000");
    END LOOP;
    expect_read(STATUS, x"0038");
    FOR i IN 4 TO 7 LOOP
      expect_read(LAP, value_of(i));
    END LOOP;
    FOR i IN 1 TO 4 LOOP
      expect_read(LAP, paused_time);
    END LOOP;
    expect_read(LAP, x"0000");
    expect_read(STATUS, x"0020");
    write_reg(LAP, x"0000");
    write_reg(CTRL, x"0002");
    expect_read(STATUS, x"0000");

    reset_device;
    write_reg(CTRL, x"0003");
    -- A press that settled while disabled must stay ignored when enabled.
    btn <= '1';
    at_cycle(220);
    write_reg(EVT_CTRL, x"0001");
    at_cycle(320);
    expect_read(EVT_CTRL, x"0001");
    expect_read(EVT_STATUS, x"0080");
    btn <= '0';
    at_cycle(550);
    btn <= '1';
    at_cycle(650);
    btn <= '0';
    -- The high level crossed just one sample and must be rejected.
    at_cycle(820);
    expect_read(EVT_STATUS, x"0080");
    btn <= '1';
    at_cycle(1250);
    expect_read(EVT_STATUS, x"0081");
    expect_read(EVT_READ, value_of(99));
    expect_read(EVT_STATUS, x"0080");

    reset_device;
    write_reg(CTRL, x"0003");
    write_reg(EVT_CTRL, x"0001");
    at_cycle(20);
    btn <= '1';
    at_cycle(197);
    -- An empty read and the first event land on the same edge.
    begin_access(EVT_READ, '0');
    check_data(x"0000");
    cycles(25);
    check_data(x"0000");
    end_access;
    expect_read(EVT_STATUS, x"0081");
    write_reg(LAP, x"0000");
    write_reg(CTRL, x"0002");
    expect_read(STATUS, x"0000");
    expect_read(EVT_READ, value_of(19));
    expect_read(EVT_STATUS, x"0080");

    reset_device;
    write_reg(CTRL, x"0003");
    write_reg(EVT_CTRL, x"0001");
    FOR i IN 0 TO 15 LOOP
      at_cycle(20 + 400 * i);
      btn <= '1';
      at_cycle(220 + 400 * i);
      btn <= '0';
    END LOOP;
    expect_read(EVT_STATUS, x"00B0");
    at_cycle(6420);
    btn <= '1';
    -- With the event FIFO full, a simultaneous pop makes room for the
    -- new press and must return the original head from that same slot.
    at_cycle(6597);
    expect_read(EVT_READ, value_of(19));
    expect_read(EVT_STATUS, x"00B0");
    at_cycle(6620);
    btn <= '0';
    at_cycle(6820);
    btn <= '1';
    at_cycle(7020);
    expect_read(EVT_STATUS, x"00F0");
    FOR i IN 1 TO 16 LOOP
      expect_read(EVT_READ, value_of(19 + 40 * i));
    END LOOP;
    expect_read(EVT_READ, x"0000");
    expect_read(EVT_STATUS, x"00C0");

    at_cycle(7220);
    btn <= '0';
    write_reg(CTRL, x"0000");
    begin_access(ELAPSED, '0');
    paused_time := io_data;
    end_access;
    write_reg(LAP, x"0000");
    at_cycle(7520);
    btn <= '1';
    at_cycle(7720);
    expect_read(EVT_STATUS, x"00C1");
    expect_read(EVT_READ, paused_time);
    btn <= '0';
    at_cycle(8020);
    btn <= '1';
    at_cycle(8220);
    expect_read(EVT_STATUS, x"00C1");
    btn <= '0';
    at_cycle(8420);
    btn <= '1';
    at_cycle(8597);
    write_reg(EVT_CTRL, x"0003");
    expect_read(EVT_STATUS, x"0080");
    expect_read(EVT_READ, x"0000");
    expect_read(STATUS, x"0001");
    expect_read(LAP, paused_time);
    write_reg(EVT_CTRL, x"0000");
    expect_read(EVT_STATUS, x"0000");

    reset_device;
    write_reg(CTRL, x"0003");
    at_cycle(65535 * CLOCKS_PER_MS + 1);
    expect_read(ELAPSED, x"FFFF");
    at_cycle(65536 * CLOCKS_PER_MS + 1);
    expect_read(ELAPSED, x"0000");
    expect_read(STATUS, x"00C0");
    write_reg(CTRL, x"0002");
    expect_read(STATUS, x"0000");
    expect_read(ELAPSED, x"0000");

    REPORT "Stopwatch peripheral tests passed" SEVERITY NOTE;
    FINISH;
  END PROCESS;
END test;
