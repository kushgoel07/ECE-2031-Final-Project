; STOPWATCH_DEMO.asm
; ECE 2031 Final Project - DE10-Standard stopwatch demo
;
; SW0 run/pause
; SW2:1 resolution (00=1ms, 01=10ms, 10=100ms, 11=1s)
; SW3 reset stopwatch
; SW4 save lap
; SW5 read lap
; SW6 read event
; SW7 event enable
; SW8 clears events
; SW9 shows the last read instead of live time
; KEY1 records an event in hardware when SW7 is up
; KEY0 resets the entire system
; LEDR3:0 lap count
; LEDR8:4 event count
; LEDR9 event capture enabled
;
; For SW6:3 and SW8, flip up to trigger and then back down before using again.
; Right display shows elapsed time in ticks (hex).
; Left display with SW9 down shows the resolution and then the status.
; Resolution 0 is 1 ms, 1 is 10 ms, 2 is 100 ms, and 3 is 1 s.
; Status adds 1 for running, 2 for lap lost, 4 for event lost, and 8 for wrapped.
; Left display with SW9 up shows the last read.
; A1 lap read, E1 event read, A0 or E0 empty, 00 nothing read yet

ORG 0
    LOADI   0
    STORE   StableSwitches
    STORE   LastSample
    STORE   LastTime
    STORE   LastTag

Scan:
    IN      Switches
    STORE   Sample
    XOR     LastSample
    JNZ     NewSample

    ; A second identical sample accepts the switch settings.
    LOAD    Sample
    XOR     StableSwitches
    AND     Sample
    STORE   Presses
    LOAD    Sample
    STORE   StableSwitches

    ; Shift the resolution into CTRL[5:4] and add RUN and one-shot RESET.
    AND     ResolutionSwitches
    SHIFT   3
    STORE   Control
    LOAD    StableSwitches
    AND     RunSwitch
    OR      Control
    STORE   Control
    LOAD    Presses
    AND     ResetSwitch
    SHIFT   -2
    OR      Control
    OUT     StopCtrl

    ; Shift SW7 into EN and the rising SW8 into CLEAR.
    LOAD    StableSwitches
    AND     EnableSwitch
    SHIFT   -7
    STORE   Control
    LOAD    Presses
    AND     ClearSwitch
    SHIFT   -7
    OR      Control
    OUT     EventCtrl

    LOAD    Presses
    AND     SaveLapSwitch
    JZERO   CheckLapRead
    OUT     StopLap

CheckLapRead:
    LOAD    Presses
    AND     ReadLapSwitch
    JZERO   CheckEventRead
    CALL    ReadLap

CheckEventRead:
    LOAD    Presses
    AND     ReadEventSwitch
    JZERO   ShowDisplay
    CALL    ReadEvent
    JUMP    ShowDisplay

NewSample:
    LOAD    Sample
    STORE   LastSample

ShowDisplay:
    IN      StopStatus
    STORE   LapStatus
    AND     LapCountMask
    STORE   LedBits
    IN      EventStatus
    STORE   EvtStatus
    AND     EventCountMask
    SHIFT   4
    OR      LedBits
    STORE   LedBits
    LOAD    EvtStatus
    AND     EnabledBit
    SHIFT   2
    OR      LedBits
    OUT     LEDs

    LOAD    StableSwitches
    AND     ViewSwitch
    JNZ     ShowLastRead

    IN      StopTime
    OUT     Hex0
    IN      StopCtrl
    AND     ResolutionBits
    STORE   DisplayBits
    LOAD    LapStatus
    AND     RunningBit
    SHIFT   -7
    OR      DisplayBits
    STORE   DisplayBits
    LOAD    LapStatus
    AND     LapLostBit
    SHIFT   -4
    OR      DisplayBits
    STORE   DisplayBits
    LOAD    EvtStatus
    AND     EventLostBit
    SHIFT   -4
    OR      DisplayBits
    STORE   DisplayBits
    LOAD    LapStatus
    AND     WrappedBit
    SHIFT   -3
    OR      DisplayBits
    OUT     Hex1
    JUMP    NextScan

ShowLastRead:
    LOAD    LastTime
    OUT     Hex0
    LOAD    LastTag
    OUT     Hex1

NextScan:
    ; Each pass takes about 18 ms at the Lab 8 CPU clock of 10 MHz.
    ; Keep scanning even on a project without the stock timer.
    LOAD    ScanDelay
DelayLoop:
    ADDI    -1
    JNZ     DelayLoop
    JUMP    Scan

; Check occupancy before the destructive read. Timestamp zero is valid.
ReadLap:
    IN      StopStatus
    AND     LapCountMask
    JZERO   LapEmpty
    IN      StopLap
    STORE   LastTime
    LOADI   &HA1
    STORE   LastTag
    RETURN
LapEmpty:
    LOADI   0
    STORE   LastTime
    LOADI   &HA0
    STORE   LastTag
    RETURN

ReadEvent:
    IN      EventStatus
    AND     EventCountMask
    JZERO   EventEmpty
    IN      EventRead
    STORE   LastTime
    LOADI   &HE1
    STORE   LastTag
    RETURN
EventEmpty:
    LOADI   0
    STORE   LastTime
    LOADI   &HE0
    STORE   LastTag
    RETURN

; Working variables
Sample:             DW 0
LastSample:         DW 0
StableSwitches:     DW 0
Presses:            DW 0
Control:            DW 0
LapStatus:          DW 0
EvtStatus:          DW 0
LedBits:            DW 0
DisplayBits:        DW 0
LastTime:           DW 0
LastTag:            DW 0

ScanDelay:          DW 30000

; Switch masks
RunSwitch:          DW &H0001
ResolutionSwitches: DW &H0006
ResetSwitch:        DW &H0008
SaveLapSwitch:      DW &H0010
ReadLapSwitch:      DW &H0020
ReadEventSwitch:    DW &H0040
EnableSwitch:       DW &H0080
ClearSwitch:        DW &H0100
ViewSwitch:         DW &H0200

; Stopwatch register masks
LapCountMask:       DW &H000F
EventCountMask:     DW &H001F
ResolutionBits:     DW &H0030
LapLostBit:         DW &H0020
EventLostBit:       DW &H0040
WrappedBit:         DW &H0040
RunningBit:         DW &H0080
EnabledBit:         DW &H0080

Switches    EQU &H00
LEDs        EQU &H01
Hex0        EQU &H04
Hex1        EQU &H05
StopCtrl    EQU &H70
StopTime    EQU &H71
StopLap     EQU &H72
StopStatus  EQU &H73
EventCtrl   EQU &H74
EventRead   EQU &H75
EventStatus EQU &H76
