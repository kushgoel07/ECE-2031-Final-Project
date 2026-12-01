# Stopwatch Peripheral – Register Map

SCOMP I/O addresses 0x70–0x7F are reserved for this peripheral. All registers are 16 bits.

The peripheral defaults to a 50 MHz `CLOCK`. Set the address, direction, and any
write data before asserting `CS`. Use one rising `CS` edge per access and allow at
least four rising `CLOCK` edges while `CS` is high before sampling read data or
ending the access. The read response stays latched until the next read. The
peripheral releases the data bus when deselected, during writes, and during reset.

## Summary

| Address | Name       | Access | Description                                      |
|---------|------------|--------|--------------------------------------------------|
| 0x70    | CTRL       | W/R    | Run/pause, reset, resolution select              |
| 0x71    | TIME       | R      | Current elapsed time                             |
| 0x72    | LAP        | W/R    | Write: record a lap · Read: pop oldest lap       |
| 0x73    | STATUS     | R      | Lap count, FIFO flags, overflow, running         |
| 0x74    | EVT_CTRL   | W/R    | Enable event capture, clear event FIFO           |
| 0x75    | EVT_READ   | R      | Pop oldest event timestamp                       |
| 0x76    | EVT_STATUS | R      | Event count, FIFO flags, enabled                 |
| 0x77–0x7F | —        | —      | Reserved for stretch features                    |

## Register Details

### 0x70 – CTRL (W/R)

| Bit(s) | Name   | Description                                                  |
|--------|--------|--------------------------------------------------------------|
| 0      | RUN    | 1 = run, 0 = pause                                           |
| 1      | RESET  | Write 1 to clear time, laps, LAP_LOST, and OVF. Reads as 0.   |
| 3:2    | —      | Unused (write 0)                                             |
| 5:4    | RES    | Resolution: 00 = 1 ms, 01 = 10 ms, 10 = 100 ms, 11 = 1 s     |
| 15:6   | —      | Unused (write 0)                                             |

Writes set RUN and RES together. To pause at 10 ms resolution, write `0x0010`.
Pausing preserves the partial tick so it can finish after resume. Resetting or
changing resolution starts a fresh tick interval. A resolution change preserves
the numeric elapsed count and queued timestamps. For a stopwatch reading in one
unit throughout, select the resolution when resetting the stopwatch.

### 0x71 – TIME (R)

Current elapsed time in units of the selected resolution. Reading does not stop or reset the count. The value wraps from `0xFFFF` to `0x0000` and sets the overflow flag. Reads, laps, and events that coincide with a timer tick use the timestamp from before that tick.

### 0x72 – LAP (W/R)

- **Write (any value):** stores the current time in the lap FIFO (holds 8 laps).
- **Read:** returns the oldest stored lap and removes it from the FIFO. Returns 0 if empty.
- If the FIFO is full, the new lap is dropped and the lap-lost flag is set.

### 0x73 – STATUS (R)

| Bit(s) | Name     | Description                                |
|--------|----------|--------------------------------------------|
| 3:0    | LAP_CNT  | Number of laps waiting in the FIFO (0–8)   |
| 4      | LAP_FULL | Lap FIFO is full                           |
| 5      | LAP_LOST | A lap was dropped because the FIFO was full|
| 6      | OVF      | Time wrapped past 0xFFFF                   |
| 7      | RUNNING  | Stopwatch is running                       |
| 15:8   | —        | Reads as 0                                 |

LAP_LOST and OVF stay set until a reset.

### 0x74 – EVT_CTRL (W/R)

| Bit(s) | Name   | Description                                         |
|--------|--------|-----------------------------------------------------|
| 0      | EN     | 1 = capture timestamps on the event input           |
| 1      | CLEAR  | Write 1 to empty the event FIFO and clear EVT_LOST  |
| 15:2   | —      | Unused (write 0)                                    |

The active-high event input is synchronized and sampled every 10 ms. Two
consecutive samples at the new level confirm a transition. A confirmed rising
edge stores the current stopwatch count, including while the stopwatch is
paused. A held button generates one event. A confirmed release rearms it.
Debouncing continues while capture is disabled.

A clear takes priority over a press on the same clock edge. Stopwatch reset
preserves the event queue. Asserting the hardware reset input resets both queues
and both controls.

### 0x75 – EVT_READ (R)

Returns the oldest event timestamp and removes it from the event FIFO (holds
16). An empty read returns 0, even if a press is captured on that clock edge.
The new event is then available on the next read. If a full FIFO is read at the
same time as a press, the read returns the old head and the press takes the slot
it freed. A press that arrives at a full queue with no simultaneous pop is
dropped and sets EVT_LOST.

### 0x76 – EVT_STATUS (R)

| Bit(s) | Name      | Description                                    |
|--------|-----------|------------------------------------------------|
| 4:0    | EVT_CNT   | Number of events waiting (0–16)                |
| 5      | EVT_FULL  | Event FIFO is full                             |
| 6      | EVT_LOST  | An event was dropped because the FIFO was full |
| 7      | EVT_EN    | Event capture is enabled                       |
| 15:8   | —         | Reads as 0                                     |

EVT_LOST stays set until EVT_CTRL.CLEAR or hardware reset.

## Example Usage

| Task                          | Instructions                                              |
|-------------------------------|-----------------------------------------------------------|
| Start at 10 ms resolution     | `OUT 0x70` with `0x0011`                                  |
| Pause (keep 10 ms)            | `OUT 0x70` with `0x0010`                                  |
| Reset                         | `OUT 0x70` with `0x0002`                                  |
| Read current time             | `IN 0x71`                                                 |
| Record a lap                  | `OUT 0x72` (any value)                                    |
| Read all laps                 | Loop: `IN 0x73`, stop when LAP_CNT = 0, else `IN 0x72`    |
| Start logging button presses  | `OUT 0x74` with `0x0001`                                  |
| Read all logged presses       | Loop: `IN 0x76`, stop when EVT_CNT = 0, else `IN 0x75`    |

## Reserved for Stretch Features (0x77–0x7F)

- Multiple independent stopwatches
- Alarm/compare register
- Lap delta (time since last lap)
- Display-ready (BCD) time format
- Snapshot-safe reads for wider counts

## Simulation

Run the self-checking testbench with GHDL from the repository root.

```sh
ghdl -a --std=08 STOPWATCH_PERIPH.vhd STOPWATCH_PERIPH_TB.vhd
ghdl -r --std=08 STOPWATCH_PERIPH_TB --assert-level=error
```

The testbench overrides `CLOCKS_PER_MS` to accelerate simulation. The default
hardware rate is 50,000 clock cycles per millisecond.
