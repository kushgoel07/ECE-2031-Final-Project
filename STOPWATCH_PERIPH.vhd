-- STOPWATCH_PERIPH.vhd
-- ECE 2031 Final Project
-- Stopwatch peripheral for SCOMP (uses I/O addresses 0x70-0x7F)
--
--   - one 16-bit stopwatch with run/pause/reset
--   - 4 resolutions: 1 ms, 10 ms, 100 ms, 1 s
--   - lap queue (8 deep) for timestamps requested by SCOMP
--   - event queue (16 deep) for timestamps captured by the button

LIBRARY IEEE;

USE IEEE.STD_LOGIC_1164.ALL;
USE IEEE.NUMERIC_STD.ALL;


ENTITY STOPWATCH_PERIPH IS
  GENERIC(
    CLOCKS_PER_MS : POSITIVE := 50000                    -- 50 MHz
  );
  PORT(
    CLOCK    : IN    STD_LOGIC;                      -- fast clock (50 MHz), used for counting
    RESETN   : IN    STD_LOGIC;
    CS       : IN    STD_LOGIC;                      -- high during an access to 0x70-0x7F
    IO_WRITE : IN    STD_LOGIC;
    IO_ADDR  : IN    STD_LOGIC_VECTOR(3 DOWNTO 0);   -- low 4 bits of the address
    IO_DATA  : INOUT STD_LOGIC_VECTOR(15 DOWNTO 0);
    BTN      : IN    STD_LOGIC                       -- button for event capture (active high)
  );
END STOPWATCH_PERIPH;


ARCHITECTURE a OF STOPWATCH_PERIPH IS

  SUBTYPE ADDRESS IS STD_LOGIC_VECTOR(3 DOWNTO 0);
  SUBTYPE WORD IS STD_LOGIC_VECTOR(15 DOWNTO 0);

  -- low four bits of the SCOMP register addresses
  CONSTANT CTRL       : ADDRESS := x"0";
  CONSTANT ELAPSED    : ADDRESS := x"1";
  CONSTANT LAP        : ADDRESS := x"2";
  CONSTANT STATUS     : ADDRESS := x"3";
  CONSTANT EVT_CTRL   : ADDRESS := x"4";
  CONSTANT EVT_READ   : ADDRESS := x"5";
  CONSTANT EVT_STATUS : ADDRESS := x"6";

  CONSTANT LAP_DEPTH   : POSITIVE := 8;
  CONSTANT EVT_DEPTH   : POSITIVE := 16;
  CONSTANT BTN_PERIOD  : POSITIVE := 10 * CLOCKS_PER_MS;
  CONSTANT MAX_PERIOD  : POSITIVE := 1000 * CLOCKS_PER_MS;
  TYPE FIFO_MEMORY IS ARRAY (NATURAL RANGE <>) OF WORD;

  -- request latched from SCOMP, synchronized into the CLOCK side
  SIGNAL access_flag  : STD_LOGIC;
  SIGNAL access_sync  : STD_LOGIC_VECTOR(2 DOWNTO 0);
  SIGNAL access_addr  : ADDRESS;
  SIGNAL access_write : STD_LOGIC;
  SIGNAL write_data   : WORD;
  SIGNAL read_data    : WORD;
  SIGNAL new_access   : STD_LOGIC;

  -- stopwatch and tick counter
  SIGNAL sw_run      : STD_LOGIC;
  SIGNAL sw_res      : STD_LOGIC_VECTOR(1 DOWNTO 0);
  SIGNAL sw_time     : UNSIGNED(15 DOWNTO 0);
  SIGNAL sw_ovf      : STD_LOGIC;
  SIGNAL tick_period : POSITIVE RANGE CLOCKS_PER_MS TO MAX_PERIOD;
  SIGNAL tick_count  : NATURAL RANGE 0 TO MAX_PERIOD - 1;

  -- lap FIFO
  SIGNAL lap_mem  : FIFO_MEMORY(0 TO LAP_DEPTH - 1);
  SIGNAL lap_rd   : NATURAL RANGE 0 TO LAP_DEPTH - 1;
  SIGNAL lap_wr   : NATURAL RANGE 0 TO LAP_DEPTH - 1;
  SIGNAL lap_cnt  : NATURAL RANGE 0 TO LAP_DEPTH;
  SIGNAL lap_lost : STD_LOGIC;

  -- event FIFO
  SIGNAL evt_mem  : FIFO_MEMORY(0 TO EVT_DEPTH - 1);
  SIGNAL evt_rd   : NATURAL RANGE 0 TO EVT_DEPTH - 1;
  SIGNAL evt_wr   : NATURAL RANGE 0 TO EVT_DEPTH - 1;
  SIGNAL evt_cnt  : NATURAL RANGE 0 TO EVT_DEPTH;
  SIGNAL evt_lost : STD_LOGIC;
  SIGNAL evt_en   : STD_LOGIC;

  -- button synchronizer and debounce timer
  SIGNAL btn_sync   : STD_LOGIC_VECTOR(1 DOWNTO 0);
  SIGNAL btn_count  : NATURAL RANGE 0 TO BTN_PERIOD - 1;
  SIGNAL btn_sample : STD_LOGIC;
  SIGNAL btn_level  : STD_LOGIC;

BEGIN

  -- ---------------------------------------------------------------
  -- SCOMP side
  -- grab one request on the rising edge of CS and hold its data while
  -- the toggle passes through the synchronizer
  -- ---------------------------------------------------------------
  PROCESS (RESETN, CS)
  BEGIN
    IF (RESETN = '0') THEN
      access_flag  <= '0';
      access_addr  <= CTRL;
      access_write <= '0';
      write_data   <= (OTHERS => '0');
    ELSIF RISING_EDGE(CS) THEN
      access_addr  <= IO_ADDR;
      access_write <= IO_WRITE;
      access_flag  <= NOT access_flag;
      IF (IO_WRITE = '1') THEN
        write_data <= IO_DATA;
      END IF;
    END IF;
  END PROCESS;

  -- a flag changing value = SCOMP started another access
  new_access <= access_sync(2) XOR access_sync(1);

  -- The CPU samples the response after the synchronized access is handled.
  -- The response stays latched for the rest of the read, even on a timer tick.
  IO_DATA <= read_data WHEN CS = '1' AND IO_WRITE = '0' AND RESETN = '1'
             ELSE (OTHERS => 'Z');


  -- ---------------------------------------------------------------
  -- select the number of 50 MHz clocks per stopwatch tick
  -- ---------------------------------------------------------------
  WITH sw_res SELECT tick_period <=
    CLOCKS_PER_MS       WHEN "00",
    10 * CLOCKS_PER_MS  WHEN "01",
    100 * CLOCKS_PER_MS WHEN "10",
    MAX_PERIOD          WHEN OTHERS;


  -- ---------------------------------------------------------------
  -- main logic (everything on CLOCK)
  -- ---------------------------------------------------------------
  PROCESS (RESETN, CLOCK)
    VARIABLE response   : WORD;
    VARIABLE lap_push   : BOOLEAN;
    VARIABLE lap_pop    : BOOLEAN;
    VARIABLE event_push : BOOLEAN;
    VARIABLE event_pop  : BOOLEAN;
  BEGIN
    IF (RESETN = '0') THEN
      access_sync <= (OTHERS => '0');
      read_data   <= (OTHERS => '0');
      sw_run      <= '0';
      sw_res      <= "00";
      sw_time     <= (OTHERS => '0');
      sw_ovf      <= '0';
      tick_count  <= 0;
      lap_rd      <= 0;
      lap_wr      <= 0;
      lap_cnt     <= 0;
      lap_lost    <= '0';
      evt_rd      <= 0;
      evt_wr      <= 0;
      evt_cnt     <= 0;
      evt_lost    <= '0';
      evt_en      <= '0';
      btn_sync    <= (OTHERS => '0');
      btn_count   <= 0;
      btn_sample  <= '0';
      btn_level   <= '0';

    ELSIF RISING_EDGE(CLOCK) THEN

      access_sync <= access_sync(1 DOWNTO 0) & access_flag;
      btn_sync    <= btn_sync(0) & BTN;

      -- count up if running
      IF (sw_run = '1') THEN
        IF (tick_count = tick_period - 1) THEN
          tick_count <= 0;
          sw_time <= sw_time + 1;
          IF (sw_time = x"FFFF") THEN
            sw_ovf <= '1';
          END IF;
        ELSE
          tick_count <= tick_count + 1;
        END IF;
      END IF;

      -- Require two consecutive 10 ms samples at the new level. Keep
      -- debouncing while disabled so enabling on a held button adds no event.
      event_push := FALSE;
      IF (btn_count = BTN_PERIOD - 1) THEN
        btn_count  <= 0;
        btn_sample <= btn_sync(1);
        IF (btn_sync(1) = btn_sample AND btn_sync(1) /= btn_level) THEN
          btn_level  <= btn_sync(1);
          event_push := btn_sync(1) = '1' AND evt_en = '1';
        END IF;
      ELSE
        btn_count <= btn_count + 1;
      END IF;

      lap_push  := FALSE;
      lap_pop   := FALSE;
      event_pop := FALSE;

      -- commands from SCOMP
      IF (new_access = '1') THEN
        IF (access_write = '1') THEN
          CASE access_addr IS

            WHEN CTRL =>              -- 0x70 CTRL
              sw_run <= write_data(0);
              sw_res <= write_data(5 DOWNTO 4);
              IF (write_data(5 DOWNTO 4) /= sw_res OR write_data(1) = '1') THEN
                tick_count <= 0;
              END IF;
              IF (write_data(1) = '1') THEN
                sw_time  <= (OTHERS => '0');
                sw_ovf   <= '0';
                lap_rd   <= 0;
                lap_wr   <= 0;
                lap_cnt  <= 0;
                lap_lost <= '0';
              END IF;

            WHEN LAP =>               -- 0x72 record a lap
              lap_push := TRUE;

            WHEN EVT_CTRL =>          -- 0x74 EVT_CTRL
              evt_en <= write_data(0);
              IF (write_data(1) = '1') THEN
                -- Clearing the FIFO takes priority over a coincident press.
                event_push := FALSE;
                evt_rd   <= 0;
                evt_wr   <= 0;
                evt_cnt  <= 0;
                evt_lost <= '0';
              END IF;

            WHEN OTHERS =>
              NULL;

          END CASE;
        ELSE
          -- what SCOMP sees when it reads each address
          response := (OTHERS => '0');
          CASE access_addr IS

            WHEN CTRL =>              -- 0x70 CTRL
              response(0)          := sw_run;
              response(5 DOWNTO 4) := sw_res;

            WHEN ELAPSED =>           -- 0x71 TIME
              response := STD_LOGIC_VECTOR(sw_time);

            WHEN LAP =>               -- 0x72 oldest lap (0 if empty)
              IF (lap_cnt /= 0) THEN
                response := lap_mem(lap_rd);
                lap_pop := TRUE;
              END IF;

            WHEN STATUS =>            -- 0x73 STATUS
              response(3 DOWNTO 0) := STD_LOGIC_VECTOR(TO_UNSIGNED(lap_cnt, 4));
              IF (lap_cnt = LAP_DEPTH) THEN
                response(4) := '1';
              END IF;
              response(5) := lap_lost;
              response(6) := sw_ovf;
              response(7) := sw_run;

            WHEN EVT_CTRL =>          -- 0x74 EVT_CTRL
              response(0) := evt_en;

            WHEN EVT_READ =>          -- 0x75 oldest event (0 if empty)
              IF (evt_cnt /= 0) THEN
                response := evt_mem(evt_rd);
                event_pop := TRUE;
              END IF;

            WHEN EVT_STATUS =>        -- 0x76 EVT_STATUS
              response(4 DOWNTO 0) := STD_LOGIC_VECTOR(TO_UNSIGNED(evt_cnt, 5));
              IF (evt_cnt = EVT_DEPTH) THEN
                response(5) := '1';
              END IF;
              response(6) := evt_lost;
              response(7) := evt_en;

            WHEN OTHERS =>
              NULL;

          END CASE;
          read_data <= response;
        END IF;
      END IF;

      -- A bus strobe can either record or read a lap. Reading an empty
      -- queue never schedules a later pop.
      IF (lap_push) THEN
        IF (lap_cnt = LAP_DEPTH) THEN
          lap_lost <= '1';
        ELSE
          lap_mem(lap_wr) <= STD_LOGIC_VECTOR(sw_time);
          lap_wr <= (lap_wr + 1) MOD LAP_DEPTH;
          lap_cnt <= lap_cnt + 1;
        END IF;
      ELSIF (lap_pop) THEN
        lap_rd <= (lap_rd + 1) MOD LAP_DEPTH;
        lap_cnt <= lap_cnt - 1;
      END IF;

      -- A hardware press can coincide with a CPU read. Return the old
      -- head and reuse its slot when full, keeping the occupancy unchanged.
      IF (event_push AND evt_cnt = EVT_DEPTH AND NOT event_pop) THEN
        evt_lost <= '1';
        event_push := FALSE;
      END IF;
      IF (event_push) THEN
        evt_mem(evt_wr) <= STD_LOGIC_VECTOR(sw_time);
        evt_wr <= (evt_wr + 1) MOD EVT_DEPTH;
      END IF;
      IF (event_pop) THEN
        evt_rd <= (evt_rd + 1) MOD EVT_DEPTH;
      END IF;
      IF (event_push AND NOT event_pop) THEN
        evt_cnt <= evt_cnt + 1;
      ELSIF (event_pop AND NOT event_push) THEN
        evt_cnt <= evt_cnt - 1;
      END IF;

    END IF;
  END PROCESS;

END a;
