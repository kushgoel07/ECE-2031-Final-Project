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

    ; Only accept the switches once two samples in a row match.
Scan:
    IN      Switches
    STORE   Sample
    XOR     LastSample
    JNZ     NewSample

    ; Find which switches were just flipped up since the last scan.
    LOAD    Sample
    XOR     StableSwitches
    AND     Sample
    STORE   Presses
    LOAD    Sample
    STORE   StableSwitches

    ; Put the resolution, run, and reset bits together and send them to CTRL.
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

    ; Send the event enable from SW7 and the clear from SW8 to EVT_CTRL.
    LOAD    StableSwitches
    AND     EnableSwitch
    SHIFT   -7
    STORE   Control
    LOAD    Presses
    AND     ClearSwitch
    SHIFT   -7
    OR      Control
    OUT     EventCtrl

    ; Save or read a lap or event if its switch was just flipped up.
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

    ; The switches changed, so wait for the next scan to make sure they settled.
NewSample:
    LOAD    Sample
    STORE   LastSample

    ; Show the lap count, event count, and capture enable on the LEDs.
ShowDisplay:
    IN      StopStatus
    STORE   StatusValue
    AND     LapCountMask
    STORE   LedBits
    IN      EventStatus
    STORE   EventStatusValue
    AND     EventCountMask
    SHIFT   4
    OR      LedBits
    STORE   LedBits
    LOAD    EventStatusValue
    AND     EnabledBit
    SHIFT   2
    OR      LedBits
    OUT     LEDs

    ; Check SW9 to pick the live view or the last read view.
    LOAD    StableSwitches
    AND     ViewSwitch
    JNZ     ShowLastRead

    ; Show the live time on the right and the resolution and status on the left.
    IN      StopTime
    OUT     Hex0
    IN      StopCtrl
    AND     ResolutionBits
    STORE   DisplayBits
    LOAD    StatusValue
    AND     RunningBit
    SHIFT   -7
    OR      DisplayBits
    STORE   DisplayBits
    LOAD    StatusValue
    AND     LapLostBit
    SHIFT   -4
    OR      DisplayBits
    STORE   DisplayBits
    LOAD    EventStatusValue
    AND     EventLostBit
    SHIFT   -4
    OR      DisplayBits
    STORE   DisplayBits
    LOAD    StatusValue
    AND     WrappedBit
    SHIFT   -3
    OR      DisplayBits
    OUT     Hex1
    JUMP    NextScan

    ; Show the last lap or event that was read and its tag.
ShowLastRead:
    LOAD    LastTime
    OUT     Hex0
    LOAD    LastTag
    OUT     Hex1

NextScan:

    ; Wait about 18 ms before scanning the switches again.
    LOAD    ScanDelay
DelayLoop:
    ADDI    -1
    JNZ     DelayLoop
    JUMP    Scan

; Check that something is saved first, since reading removes it and 0 can be a real time.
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
StatusValue:        DW 0
EventStatusValue:   DW 0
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
