# DE10-Standard stopwatch demo

Start with all switches down, then press KEY0. All displayed times are
hexadecimal tick counts. In live view, the left display shows the resolution
code followed by a status digit. The right display shows the elapsed count.

| Control | Action |
|---|---|
| SW0 | Up runs or resumes, down pauses. |
| SW2:SW1 | Selects resolution: `00` = 1 ms, `01` = 10 ms, `10` = 100 ms, `11` = 1 s. |
| SW3 | Resets elapsed time and clears laps and stopwatch flags. |
| SW4 | Saves a lap timestamp. |
| SW5 | Reads and removes the oldest lap. |
| SW6 | Reads and removes the oldest button event. |
| SW7 | Up enables event capture, down disables it. |
| SW8 | Clears the event queue and event-lost flag. |
| SW9 | Down shows live time, up shows the last queue read. |
| KEY1 | Captures an event timestamp in hardware when SW7 is up. |
| KEY0 | Resets the system. |

For SW3–SW6 and SW8, hold the switch up for at least a tenth of a second and
then down for at least a tenth of a second before using it again. The program
samples about every 18 ms and waits for two matching samples. KEY1 uses the
stopwatch's own hardware debounce.

## What to show

1. Raise SW2 and SW0. The left display reads `21` for 100 ms ticks and running.
   Lower SW0 to freeze the right display, then raise it to resume. Change
   SW2:SW1 and tap SW3 to start a fresh count at the new resolution.
2. Tap SW4 twice at different times. LEDR[3:0] shows two saved laps in binary.
   Raise SW9 and tap SW5 twice. The right display shows the timestamps in
   chronological order and the left shows `A1`. A third read shows `A0 0000`.
3. Raise SW7. LEDR9 turns on. Press KEY1 twice, with a release between
   presses. LEDR[8:4] shows two queued events. Tap SW6 to show the oldest
   timestamp with tag `E1`. A read from an empty event queue shows
   `E0 0000`. Tap SW8 to clear the queue. Lower SW7 and press KEY1 again
   to show that capture is off.
4. For the limits, leave SW9 down to see the live status digit. Save 9 laps
   without reading them to show a full queue of 8 and lap-lost bit 1. Press
   KEY1 17 times without reading to show a full event queue of 16 and
   event-lost bit 2. For time rollover, select 1 ms, reset, and run for about
   66 seconds. The count wraps and status bit 3 stays set until SW3 is used.

The live status digit packs running (bit 0), lap lost (bit 1), event lost
(bit 2), and time wrapped (bit 3). The queue counts stay visible in both
views. A full queue reads 8 laps or 16 events. The last-read view keeps its
previous result until another read or KEY0, including when a queue is cleared.

## Build and load

1. Start with a copy of the Lab 8 Quartus project for the DE10-Standard
   (device `5CSXFC6D6F31C6`). Keep its SCOMP processor, PLL,
   switch, LED, and display I/O blocks, and board pin assignments.
2. Assemble [STOPWATCH_DEMO.asm](STOPWATCH_DEMO.asm) with the course SCASM
   and put the resulting `STOPWATCH_DEMO.mif` beside `SCOMP.qpf`. In
   `SCOMP.vhd`, change the memory's `init_file` to `"STOPWATCH_DEMO.mif"`.
3. Copy [STOPWATCH_PERIPH.vhd](STOPWATCH_PERIPH.vhd) and
   [STOPWATCH_DEMO_TOP.vhd](STOPWATCH_DEMO_TOP.vhd) to the project. In
   `SCOMP.qsf`, replace the top-level assignment with the one below and add
   the other lines if they are absent. Keep the stock `HEX_DISP_6.bdf` and
   `PLL_main.qip` in the project.

   ```tcl
   set_global_assignment -name TOP_LEVEL_ENTITY STOPWATCH_DEMO_TOP
   set_global_assignment -name VHDL_FILE STOPWATCH_PERIPH.vhd
   set_global_assignment -name VHDL_FILE STOPWATCH_DEMO_TOP.vhd
   set_global_assignment -name VHDL_INPUT_VERSION VHDL_2008
   set_location_assignment PIN_AK4 -to KEY1
   set_instance_assignment -name IO_STANDARD "3.3-V LVTTL" -to KEY1
   ```

   The demo top uses the board's 50 MHz clock for the stopwatch, the
   Lab 8 PLL's 10 MHz output for SCOMP. A short software delay paces
   the display and switch reads. The demo asserts the stopwatch's
   `CS` only during SCOMP accesses to `0x70–0x7F`.
   If the project has no timing constraints, add `SCOMP.sdc` as an SDC
   file in Quartus and put these lines in it.

   ```tcl
   create_clock -name clock_50 -period 20.000 [get_ports {clock_50}]
   derive_pll_clocks
   derive_clock_uncertainty
   ```

4. Compile in Quartus and program `output_files/SCOMP.sof` using the
   Programmer and USB-Blaster. Press KEY0 before starting the demo.

For a quick board check, raise SW7 and verify that LEDR9 turns on. Lower
SW7 and check that it turns off. Then raise SW2 and SW0 and check that
the left display shows `21` and the right count advances.
