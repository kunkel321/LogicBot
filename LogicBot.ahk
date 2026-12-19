#Requires AutoHotkey v2.0
#SingleInstance Force

/*
===============================================================================
  LogicBot  --  Version date: 12-19-2026 
  A LightBot-style programming puzzle.

  You don't drive the bot.  You WRITE A PROGRAM and then watch it run.
  Fill the MAIN track with instructions, hit Run, and the bot executes them
  one at a time.  Light every blue tile to finish the level.

  MAIN is short on purpose.  P1 and P2 are sub-procedures -- a procedure can
  call itself, which is how a 3-instruction program walks a 12-tile corridor.

  INSTRUCTIONS
    Forward   walk one tile, but ONLY onto a tile at the same height
    Turn L/R  rotate in place 90 degrees
    Jump      hop UP exactly one level, or DROP DOWN any number of levels
    Light     toggle the light on the tile you're standing on
    P1 / P2   run that procedure (recursion allowed -- tail calls are free)

    A move that can't happen is harmless: the bot just bumps and continues.

  MOUSE
    Click a palette icon ....... appends it to the active track
    Drag a palette icon ........ drops it into a specific slot
    Drag a slot ................ reorders / moves between tracks
    Drag a slot off the tracks .. deletes it
    Click a filled slot ........ deletes it
    Click an empty slot ........ makes that track active
    Rotate buttons (board) ..... quarter-turn the camera CCW / CW
    Show arrow checkbox ........ show / hide the arrow ahead of the bot

  VIEW
    Q / E rotate the camera a quarter turn CCW / CW so tiles hidden behind tall
    columns come into view; the board swings smoothly round.  It's purely visual -- the program, the bot's
    facing and the run in progress are untouched, so you can rotate mid-run.
    Each level opens in its default view.

  KEYBOARD  (only while this window is focused)
    F / Up ...... Forward          Enter ....... Run / Stop
    A / Left .... Turn Left        Space ....... Single step
    D / Right ... Turn Right       Esc ......... Stop and reset the board
    J ........... Jump             Backspace ... delete last instruction
    L ........... Light            Delete ...... clear the active track
    1 / 2 ....... call P1 / P2     Ctrl+R ...... clear ALL tracks
    Tab ......... next track       N / P ....... next / previous level
    F1 .......... help overlay     Ctrl+S ...... cycle speed
    Q / E ....... rotate view CCW / CW
    Wheel / Up / Down / PgUp / PgDn scroll the help overlay.

  48 levels, from a four-step walk to a five-tier pyramid.  The board scales
  itself to fit, so tall levels shrink rather than run off the top.

  RENDERING
    Plain GDI, one off-screen DIB, BitBlt'ed to the window client area each
    frame at ~30fps.  No Gdip_All.ahk, no compiled EXE, no dependencies.
    The window is fixed-size and -DPIScale so canvas pixels map 1:1 to
    client pixels (that's what keeps the mouse hit-testing honest).

  FILES
    LogicBot.ini  -- speed, show-arrow setting, highest level unlocked, best
                     instruction count per level.  Written next to the script.

  Steve / kunkel321 -- AHK v2
===============================================================================
*/

; ============================== CONSTANTS ====================================

global CW := 920            ; canvas width
global CH := 660            ; canvas height
global PANEL_Y := 386       ; top of the program panel
global BOARD_CX := 460      ; board centering target
global BOARD_CY := 219

global TW := 60             ; iso tile width
global TH := 30             ; iso tile height
global TZ := 22             ; pixels per height level

global PI := 3.14159265358979

global SLOT_W := 44
global SLOT_GAP := 4
global TRACK_X := 88
global PAL_X := 16
global PAL_Y := 396
global PAL_W := 46
global PAL_GAP := 6

global CODES := ["F", "<", ">", "^", "*", "1", "2"]
global TRACKS := ["main", "p1", "p2"]

; ---- palette ---------------------------------------------------------------
global COL_BG        := 0x171B26
global COL_PANEL     := 0x212736
global COL_SLOT      := 0x2C3346
global COL_SLOTEDGE  := 0x3B4459
global COL_TEXT      := 0xE7EBF3
global COL_DIM       := 0x8C95AB
global COL_ACCENT    := 0x5AB0F0
global COL_GOOD      := 0x7BD88F
global COL_WARN      := 0xF2A65A

global COL_TOP       := 0xBCC3D2
global COL_LEFT      := 0x8C93A6
global COL_RIGHT     := 0x6E7488
global COL_LTOP_OFF  := 0x3D5C8C
global COL_LTOP_ON   := 0xFFD24A
global COL_BOT_BODY  := 0x4FC3F7
global COL_BOT_HEAD  := 0xE6F3FD
global COL_BOT_EDGE  := 0x1A5A80
global COL_BOT_PACK  := 0x2A6F9E    ; backpack and visor
global VISOR_HALF    := 1.45        ; half the visor's wrap, in radians (PI/2 = ear to ear)
global EYE_SPREAD    := 0.55        ; each eye's angle from dead ahead, in radians
global COL_ARROW     := 0xFF6A2B    ; facing arrow
global COL_ARROWEDGE := 0x3A1408

global INSCOL := Map(  "F", 0x4CAF6A
                     , "<", 0x4A90D9
                     , ">", 0x4A90D9
                     , "^", 0xE8974A
                     , "*", 0xE8C63F
                     , "1", 0xA46BD0
                     , "2", 0xD9628F )

global INSNAME := Map(
    "F", "FORWARD  -  walk one tile, but only onto a tile at the same height",
    "<", "TURN LEFT  -  rotate 90 degrees in place; nothing else moves",
    ">", "TURN RIGHT  -  rotate 90 degrees in place; nothing else moves",
    "^", "JUMP  -  hop UP exactly one level, or DROP DOWN any number of levels",
    "*", "LIGHT  -  toggle the lamp on the tile you are standing on",
    "1", "CALL P1  -  run procedure 1; P1 is allowed to call itself",
    "2", "CALL P2  -  run procedure 2; P2 is allowed to call itself")

global IniFile := A_ScriptDir "\LogicBot.ini"

; ============================== LEVELS =======================================
; h[]   : one string per row.  '.' = no tile, '0'-'9' = tile of that height,
;         'a'-'z' = heights 10-35 (Corkscrew and Babel use these).
; lit[] : same shape.  '*' = this tile is a light.
; sx,sy : start cell (1-based).  sf : facing.  0=+x  1=+y  2=-x  3=-y
; lim   : slot limits for [MAIN, P1, P2].  0 = track not available.

global Levels := [
  { name: "First Light"
  , hint: "Walk to the blue tile, then switch it on."
  , h:   ["11111"]
  , lit: ["....*"]
  , sx: 1, sy: 1, sf: 0, lim: [12, 0, 0] },
  { name: "Turn Here"
  , hint: "Forward only moves you in the direction you face."
  , h:   ["111", "..1", "..1"]
  , lit: ["...", "...", "..*"]
  , sx: 1, sy: 1, sf: 0, lim: [12, 0, 0] },
  { name: "Stairway"
  , hint: "Forward refuses to change height. Jump goes up exactly one."
  , h:   ["12345"]
  , lit: ["....*"]
  , sx: 1, sy: 1, sf: 0, lim: [12, 0, 0] },
  { name: "Long Drop"
  , hint: "Jump also drops you down -- any distance, no damage."
  , h:   ["33311"]
  , lit: ["....*"]
  , sx: 1, sy: 1, sf: 0, lim: [12, 0, 0] },
  { name: "Two Lamps"
  , hint: "You start facing south. Light the tile under you first."
  , h:   ["111", "1.1", "111"]
  , lit: ["*..", "...", "..*"]
  , sx: 1, sy: 1, sf: 1, lim: [12, 0, 0] },
  { name: "Do It Again"
  , hint: "Five lamps, one repeating pattern. P1 holds three instructions."
  , h:   ["1111111111"]
  , lit: ["*.*.*.*.*."]
  , sx: 1, sy: 1, sf: 0, lim: [12, 3, 0] },
  { name: "Climbing Crew"
  , hint: "The same two moves, over and over. Bumping the top step is fine."
  , h:   ["123456"]
  , lit: ["*****."]
  , sx: 1, sy: 1, sf: 0, lim: [12, 2, 0] },
  { name: "Both Ways"
  , hint: "One procedure can light a row travelling east OR west."
  , h:   ["1111", "1111", "1111"]
  , lit: ["****", "....", "****"]
  , sx: 1, sy: 1, sf: 0, lim: [12, 8, 0] },
  { name: "Again and Again"
  , hint: "MAIN has two slots and there are twelve lamps. P1 may call P1."
  , h:   ["111111111111"]
  , lit: ["************"]
  , sx: 1, sy: 1, sf: 0, lim: [2, 3, 0] },
  { name: "Endless Stairs"
  , hint: "Same trick as before, one rung higher."
  , h:   ["123456"]
  , lit: ["******"]
  , sx: 1, sy: 1, sf: 0, lim: [2, 3, 0] },
  { name: "The Ring"
  , hint: "Twelve tiles, four identical sides. Let the corners belong to the next side."
  , h:   ["1111", "1..1", "1..1", "1111"]
  , lit: ["****", "*..*", "*..*", "****"]
  , sx: 1, sy: 1, sf: 0, lim: [4, 8, 0] },
  { name: "Spiral Tower"
  , hint: "Two steps up, then a turn. Then do that four times."
  , h:   ["123", "8.4", "765"]
  , lit: ["***", "*.*", "***"]
  , sx: 1, sy: 1, sf: 0, lim: [4, 6, 4] },
  { name: "Comb"
  , hint: "One row procedure, used three times. MAIN drives between the rows."
  , h:   ["11111", "11111", "11111", "11111", "11111"]
  , lit: ["*****", ".....", "*****", ".....", "*****"]
  , sx: 1, sy: 1, sf: 0, lim: [12, 9, 0] },
  { name: "Bounce"
  , hint: "Up one, down one, up one. Jump handles both directions."
  , h:   ["1212121212"]
  , lit: ["**********"]
  , sx: 1, sy: 1, sf: 0, lim: [2, 3, 0] },
  { name: "Switchback"
  , hint: "You climb, you double back, you climb again. Same ladder both times."
  , h:   ["18", "27", "36", "45"]
  , lit: ["**", "**", "**", "**"]
  , sx: 1, sy: 1, sf: 1, lim: [6, 7, 0] },
  { name: "Upstairs Downstairs"
  , hint: "One procedure serves the high road and the low road. Mind the gap between."
  , h:   ["3333", "1111"]
  , lit: ["****", "****"]
  , sx: 1, sy: 1, sf: 0, lim: [6, 7, 0] },
  { name: "Ziggurat"
  , hint: "Flat along each side, a step down at every corner."
  , h:   ["4443", "1..3", "1..3", "1222"]
  , lit: ["****", "*..*", "*..*", "****"]
  , sx: 1, sy: 1, sf: 0, lim: [4, 8, 0] },
  { name: "Two Tempos"
  , hint: "Two sides are flat and two are stairs. That is two different procedures."
  , h:   ["1111", "2..2", "3..3", "4444"]
  , lit: ["****", "*..*", "*..*", "****"]
  , sx: 1, sy: 1, sf: 0, lim: [4, 7, 7] },
  { name: "Step Pyramid"
  , hint: "Ring the terrace three times, then let P2 finish the lap and take the summit."
  , h:   ["11111", "12221", "12321", "12221", "11111"]
  , lit: [".....", ".***.", ".***.", ".***.", "....."]
  , sx: 2, sy: 2, sf: 0, lim: [4, 5, 6] },
  { name: "Zigzag Field"
  , hint: "Right then left, right then left. Wrap the whole wiggle in one procedure."
  , h:   ["111111", "111111", "111111", "111111", "111111", "111111"]
  , lit: ["**....", ".**...", "..**..", "...**.", "....**", ".....*"]
  , sx: 1, sy: 1, sf: 0, lim: [2, 7, 0] },
  { name: "Corkscrew"
  , hint: "Twelve storeys, four identical sides. Let the corner belong to the next side."
  , h:   ["1234", "c..5", "b..6", "a987"]
  , lit: ["****", "*..*", "*..*", "****"]
  , sx: 1, sy: 1, sf: 0, lim: [4, 8, 0] },
  { name: "Cathedral"
  , hint: "P1 has two slots. Build the side out of P1s, then build the ring out of sides."
  , h:   ["111111", "1....1", "1....1", "1....1", "1....1", "111111"]
  , lit: ["******", "*....*", "*....*", "*....*", "*....*", "******"]
  , sx: 1, sy: 1, sf: 0, lim: [4, 2, 6] },
  { name: "Babel"
  , hint: "Sixteen storeys. The pattern has not changed since Corkscrew -- only the length."
  , h:   ["12345", "g...6", "f...7", "e...8", "dcba9"]
  , lit: ["*****", "*...*", "*...*", "*...*", "*****"]
  , sx: 1, sy: 1, sf: 0, lim: [4, 10, 0] },
  { name: "Concentric"
  , hint: "Outer ring, then climb onto the inner one. The inner ring turns the other way."
  , h:   ["11111", "12221", "12.21", "12221", "11111"]
  , lit: ["*****", "*****", "**.**", "*****", "*****"]
  , sx: 1, sy: 1, sf: 0, lim: [12, 9, 5] }
]

; Levels 25-36.  To add more, append another { ... } here (or another Levels.Push).
Levels.Push(
  { name: "Rough Ground"
  , hint: "Some steps are flat, some go up, some go down. A move that bumps costs you nothing."
  , h:   ["1223344122311"]
  , lit: [".*.*.*.**.***"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 4, 0] },
  { name: "Relay Race"
  , hint: "P1 may call P2, and P2 may call P1."
  , h:   ["12....", ".23...", "..34..", "...45.", "....56", ".....6"]
  , lit: [".*....", ".**...", "..**..", "...**.", "....**", ".....*"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 4, 4] },
  { name: "Figure Eight"
  , hint: "Two loops, one crossing. Both loops can be walked turning the same way."
  , h:   ["111..", "1.1..", "11111", "..1.1", "..111"]
  , lit: ["***..", "*.*..", "*****", "..*.*", "..***"]
  , sx: 3, sy: 3, sf: 0, lim: [1, 5, 7] },
  { name: "Terraces"
  , hint: "Mow the hillside: east, up a step, west, up a step."
  , h:   ["1111", "2222", "3333", "4444", "5555", "6666"]
  , lit: ["****", "****", "****", "****", "****", "****"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 4, 11] },
  { name: "Starfish"
  , hint: "Light on the way out, or on the way back -- but not both."
  , h:   ["...1...", "...2...", "...3...", "1234321", "...3...", "...2...", "...1..."]
  , lit: ["...*...", "...*...", "...*...", "***.***", "...*...", "...*...", "...*..."]
  , sx: 4, sy: 4, sf: 0, lim: [1, 12, 3] },
  { name: "Snail Shell"
  , hint: "The sides keep getting shorter. Walls are free brakes -- overshoot on purpose."
  , h:   ["1111111", "......1", "11111.1", "1...1.1", "1.111.1", "1.....1", "1111111"]
  , lit: ["......*", ".......", "*...*..", ".......", "..*.*..", ".......", "*.....*"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 9, 0] },
  { name: "Crooked Street"
  , hint: "Right, left, right, left -- but no two blocks are the same length."
  , h:   ["1111.....", "...111...", ".....1...", ".....1...", ".....1...", ".....11..", "......1..", "......111"]
  , lit: ["...*.....", "...*.*...", ".........", ".........", ".........", ".....**..", ".........", "......*.*"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 5, 5] },
  { name: "Checkerboard"
  , hint: "Every second tile, all the way there and all the way back."
  , h:   ["111111", "111111", "111111", "111111", "111111", "111111"]
  , lit: ["*.*.*.", ".*.*.*", "*.*.*.", ".*.*.*", "*.*.*.", ".*.*.*"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 3, 13] },
  { name: "Even Steven"
  , hint: "Bump into a wall and Light still flips the lamp. Flip it twice and nobody will know."
  , h:   ["1111111", "......1", "11111.1", "1...1.1", "1.111.1", "1.....1", "1111111"]
  , lit: ["*******", "......*", "*****.*", "*...*.*", "*.***.*", "*.....*", "*******"]
  , sx: 1, sy: 1, sf: 0, lim: [2, 5, 4] },
  { name: "Pinball"
  , hint: "Roll until something stops you, then turn. The pillars are on your side."
  , h:   ["1114111", "1411411", "1114111", "4114114", "1111111", "1111111", "1144411"]
  , lit: ["..*..**", ".......", "....*.*", ".......", "*.....*", "*.*....", ".....**"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 9, 0] },
  { name: "Goat Path"
  , hint: "The snail shell again, but somebody left the ground unfinished."
  , h:   ["1122345", "......6", "97778.6", "8...8.7", "7.876.5", "7.....3", "6876544"]
  , lit: ["......*", ".......", "*...*..", ".......", "..*.*..", ".......", "*.....*"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 7, 4] },
  { name: "Grand Tour"
  , hint: "Walk or hop until the city stops you. Right, right, left. Repeat until dawn."
  , h:   ["1112252", "1412223", "4212215", "3242242", "5212515", "3312413", "2314213"]
  , lit: ["....*..", ".....**", ".*...*.", "...**..", ".**....", "..**...", "......."]
  , sx: 1, sy: 1, sf: 0, lim: [1, 9, 7] }
)

; Levels 37-48.
Levels.Push(
  { name: "Radiator"
  , hint: "Down a fin, light the foot, back up, along to the next one."
  , h:   ["4444444", "3.3.3.3", "2.2.2.2", "1.1.1.1"]
  , lit: [".......", ".......", ".......", "*.*.*.*"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 10, 3] },
  { name: "Pinwheel"
  , hint: "Every blade is the same blade. The trick is getting home facing a useful way."
  , h:   ["..11.", "1.1..", "11111", "..1.1", ".11.."]
  , lit: ["..**.", "*....", "*...*", "....*", ".**.."]
  , sx: 3, sy: 3, sf: 0, lim: [1, 12, 2] },
  { name: "Chain Links"
  , hint: "Down one side of the chain and home along the other. The joints stay dark."
  , h:   ["111....", "1.1....", "11111..", "..1.1..", "..11111", "....1.1", "....111"]
  , lit: ["***....", "*.*....", "**.**..", "..*.*..", "..**.**", "....*.*", "....***"]
  , sx: 1, sy: 1, sf: 0, lim: [8, 4, 4] },
  { name: "Diamond"
  , hint: "There is no diagonal instruction, so build one."
  , h:   ["1111111", "1111111", "1111111", "1111111", "1111111", "1111111", "1111111"]
  , lit: ["...*...", "..*.*..", ".*...*.", "*.....*", ".*...*.", "..*.*..", "...*..."]
  , sx: 4, sy: 1, sf: 0, lim: [1, 5, 5] },
  { name: "Greek Key"
  , hint: "Up, over, down, over. Every leg is the same length."
  , h:   ["111.111.1", "1.1.1.1.1", "1.111.111"]
  , lit: ["***.***.*", "*.*.*.*.*", "..***.***"]
  , sx: 1, sy: 3, sf: 0, lim: [1, 4, 9] },
  { name: "Ricochet"
  , hint: "P1 is the engine. This time MAIN has to do the steering, and nothing repeats."
  , h:   ["1111111", "1111111", "3111111", "1113113", "3311111", "1111111", "3111131"]
  , lit: ["..*...*", ".......", ".*....*", ".**....", ".......", ".......", "......."]
  , sx: 1, sy: 1, sf: 0, lim: [11, 7, 0] },
  { name: "Fire Escape"
  , hint: "Three up, landing, three up, landing. Mind which way you turn."
  , h:   ["defg", "dcba", "789a", "7654", "1234"]
  , lit: ["****", "****", "****", "****", "****"]
  , sx: 1, sy: 5, sf: 0, lim: [2, 6, 11] },
  { name: "X Marks the Spot"
  , hint: "Four diagonals, and you have to come home after each one."
  , h:   ["1111111", "1111111", "1111111", "1111111", "1111111", "1111111", "1111111"]
  , lit: ["*.....*", ".*...*.", "..*.*..", "...*...", "..*.*..", ".*...*.", "*.....*"]
  , sx: 4, sy: 4, sf: 0, lim: [2, 4, 14] },
  { name: "Four Towers"
  , hint: "Circle each tower once. You end every lap exactly where you started it."
  , h:   ["1111111", "1311131", "1111111", "1111111", "1111111", "1311131", "1111111"]
  , lit: ["***.***", "*.*.*.*", "***.***", ".......", "***.***", "*.*.*.*", "***.***"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 5, 12] },
  { name: "Rooftops"
  , hint: "Ricochet, but the streets have stairs. Plan the whole route before you press Run."
  , h:   ["1122121", "1124122", "1411421", "2341223", "2211233", "1414232", "1212113"]
  , lit: [".....*.", "**.....", ".......", ".......", ".*...*.", ".......", "*......"]
  , sx: 1, sy: 1, sf: 0, lim: [11, 7, 0] },
  { name: "Metropolis"
  , hint: "Grand Tour was the small town. Find the rhythm of the turns."
  , h:   ["12234222", "22121321", "25222411", "22324211", "21252112", "11352211", "22211434", "13211113"]
  , lit: ["...**..*", "*..*....", "..*.*...", ".*.*....", "....*..*", "*.*.....", "........", ".*..*..."]
  , sx: 1, sy: 1, sf: 0, lim: [1, 9, 9] },
  { name: "The Great Pyramid"
  , hint: "Lap, climb, lap, climb. Each lap is shorter, and Forward will not walk off a ledge."
  , h:   ["111111111", "122222221", "123333321", "123444321", "123454321", "123444321", "123333321", "122222221", "111111111"]
  , lit: ["*.......*", ".*.....*.", "..*...*..", "...*.*...", "....*....", "...*.*...", "..*...*..", ".*.....*.", "*.......*"]
  , sx: 1, sy: 1, sf: 0, lim: [1, 10, 9] }
)

; ============================== STATE ========================================

global G := { level: 1, unlocked: 1, speed: 2
            , grid: [], rows: 0, cols: 0
            , ox: 0, oy: 0
            , px: 1, py: 1, pf: 0, bf: 0.0
            , prog: Map("main", [], "p1", [], "p2", [])
            , limits: Map("main", 12, "p1", 0, "p2", 0)
            , active: "main"
            , stack: [], running: false, won: false, celebrated: false
            , steps: 0, anim: "", hi: ""
            , msg: "", msgKind: 0
            , best: Map()
            , mx: -1, my: -1, hover: ""
            , press: "", drag: false
            , help: false, helpScroll: 0, helpMax: 0
            , sc: 1.0, tw: 60, th: 30, tz: 22
            , view: 0                             ; where the camera is headed, 0-3
            , va: 0, qv: 0, vk: 0, vc: 1, vs: 0   ; where it is now -- see SetAngle()
            , turn: ""
            , showArrow: 1
            , last: 0
            , durMove: 240, durTurn: 200, durJump: 280, durLight: 170, durBump: 180 }

global Cv := ""
global GameGui := ""
global GameHwnd := 0
global BtnDefs := []
global BtnRects := []

; ============================== GDI CANVAS ===================================

class Canvas {
    __New(w, h) {
        this.W := w, this.H := h
        hdcScreen := DllCall("GetDC", "Ptr", 0, "Ptr")
        this.hdc := DllCall("CreateCompatibleDC", "Ptr", hdcScreen, "Ptr")
        this.hbm := DllCall("CreateCompatibleBitmap", "Ptr", hdcScreen, "Int", w, "Int", h, "Ptr")
        DllCall("ReleaseDC", "Ptr", 0, "Ptr", hdcScreen)
        this.hbmOld := DllCall("SelectObject", "Ptr", this.hdc, "Ptr", this.hbm, "Ptr")
        this.brushes := Map(), this.pens := Map(), this.fonts := Map()
        this.nullBrush := DllCall("GetStockObject", "Int", 5, "Ptr")   ; NULL_BRUSH
        this.nullPen   := DllCall("GetStockObject", "Int", 8, "Ptr")   ; NULL_PEN
        DllCall("SetBkMode", "Ptr", this.hdc, "Int", 1)                ; TRANSPARENT
        this.rc := Buffer(16, 0)
        this.pbuf := Buffer(8 * 16, 0)
        this.pbufN := 16
    }

    BGR(c) => ((c & 0xFF) << 16) | (c & 0xFF00) | ((c >> 16) & 0xFF)

    Brush(c) {
        if this.brushes.Has(c)
            return this.brushes[c]
        return this.brushes[c] := DllCall("CreateSolidBrush", "UInt", this.BGR(c), "Ptr")
    }

    Pen(c, w := 1) {
        key := c "|" w
        if this.pens.Has(key)
            return this.pens[key]
        return this.pens[key] := DllCall("CreatePen", "Int", 0, "Int", w, "UInt", this.BGR(c), "Ptr")
    }

    Font(size, weight := 400, face := "Segoe UI") {
        key := face "|" size "|" weight
        if this.fonts.Has(key)
            return this.fonts[key]
        return this.fonts[key] := DllCall("Gdi32\CreateFontW"
            , "Int", -size, "Int", 0, "Int", 0, "Int", 0
            , "Int", weight, "UInt", 0, "UInt", 0, "UInt", 0
            , "UInt", 1, "UInt", 0, "UInt", 0, "UInt", 4, "UInt", 0
            , "Str", face, "Ptr")
    }

    Select(fill, edge, edgeW := 1) {
        DllCall("SelectObject", "Ptr", this.hdc, "Ptr", (fill = -1) ? this.nullBrush : this.Brush(fill))
        DllCall("SelectObject", "Ptr", this.hdc, "Ptr", (edge = -1) ? this.nullPen   : this.Pen(edge, edgeW))
    }

    Fill(x, y, w, h, c) {
        NumPut("Int", Round(x), "Int", Round(y), "Int", Round(x + w), "Int", Round(y + h), this.rc)
        DllCall("FillRect", "Ptr", this.hdc, "Ptr", this.rc, "Ptr", this.Brush(c))
    }

    Rect(x, y, w, h, fill, edge := -1, edgeW := 1) {
        this.Select(fill, edge, edgeW)
        DllCall("Rectangle", "Ptr", this.hdc, "Int", Round(x), "Int", Round(y)
                           , "Int", Round(x + w), "Int", Round(y + h))
    }

    Round_(x, y, w, h, r, fill, edge := -1, edgeW := 1) {
        this.Select(fill, edge, edgeW)
        DllCall("RoundRect", "Ptr", this.hdc, "Int", Round(x), "Int", Round(y)
                           , "Int", Round(x + w), "Int", Round(y + h)
                           , "Int", r * 2, "Int", r * 2)
    }

    Ellipse(x, y, w, h, fill, edge := -1, edgeW := 1) {
        this.Select(fill, edge, edgeW)
        DllCall("Ellipse", "Ptr", this.hdc, "Int", Round(x), "Int", Round(y)
                         , "Int", Round(x + w), "Int", Round(y + h))
    }

    Poly(pts, fill, edge := -1, edgeW := 1) {
        n := pts.Length
        if (this.pbufN < n)
            this.pbuf := Buffer(8 * n, 0), this.pbufN := n
        for i, p in pts {
            NumPut("Int", Round(p[1]), this.pbuf, (i - 1) * 8)
            NumPut("Int", Round(p[2]), this.pbuf, (i - 1) * 8 + 4)
        }
        this.Select(fill, edge, edgeW)
        DllCall("Polygon", "Ptr", this.hdc, "Ptr", this.pbuf, "Int", n)
    }

    Line(x1, y1, x2, y2, c, w := 1) {
        DllCall("SelectObject", "Ptr", this.hdc, "Ptr", this.Pen(c, w))
        DllCall("MoveToEx", "Ptr", this.hdc, "Int", Round(x1), "Int", Round(y1), "Ptr", 0)
        DllCall("LineTo", "Ptr", this.hdc, "Int", Round(x2), "Int", Round(y2))
    }

    ; flags: DT_CENTER 0x1, DT_RIGHT 0x2, DT_VCENTER 0x4, DT_SINGLELINE 0x20
    Txt(s, x, y, w, h, col, size := 12, weight := 400, flags := 0x25) {
        DllCall("SelectObject", "Ptr", this.hdc, "Ptr", this.Font(size, weight))
        DllCall("SetTextColor", "Ptr", this.hdc, "UInt", this.BGR(col))
        NumPut("Int", Round(x), "Int", Round(y), "Int", Round(x + w), "Int", Round(y + h), this.rc)
        DllCall("DrawTextW", "Ptr", this.hdc, "Str", s, "Int", -1, "Ptr", this.rc, "UInt", flags)
    }

    Clip(x, y, w, h) {
        DllCall("SelectClipRgn", "Ptr", this.hdc, "Ptr", 0)
        DllCall("IntersectClipRect", "Ptr", this.hdc, "Int", Round(x), "Int", Round(y)
                                   , "Int", Round(x + w), "Int", Round(y + h))
    }

    ClipOff() {
        DllCall("SelectClipRgn", "Ptr", this.hdc, "Ptr", 0)
    }

    Blit(hwnd) {
        hdcWin := DllCall("GetDC", "Ptr", hwnd, "Ptr")
        DllCall("BitBlt", "Ptr", hdcWin, "Int", 0, "Int", 0, "Int", this.W, "Int", this.H
                        , "Ptr", this.hdc, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
        DllCall("ReleaseDC", "Ptr", hwnd, "Ptr", hdcWin)
    }

    Dispose() {
        for k, v in this.brushes
            DllCall("DeleteObject", "Ptr", v)
        for k, v in this.pens
            DllCall("DeleteObject", "Ptr", v)
        for k, v in this.fonts
            DllCall("DeleteObject", "Ptr", v)
        DllCall("SelectObject", "Ptr", this.hdc, "Ptr", this.hbmOld)
        DllCall("DeleteObject", "Ptr", this.hbm)
        DllCall("DeleteDC", "Ptr", this.hdc)
    }
}

; ============================== STARTUP ======================================

BuildButtons()
LoadSettings()
ApplySpeed()

GameGui := Gui("-DPIScale -MaximizeBox -Resize", "LogicBot")
GameGui.BackColor := ColStr(COL_BG)
GameGui.MarginX := 0, GameGui.MarginY := 0
GameGui.OnEvent("Close", OnGuiClose)
GameGui.OnEvent("Escape", OnGuiEscape)
GameGui.Show("w" CW " h" CH)
GameHwnd := GameGui.Hwnd

Cv := Canvas(CW, CH)

OnMessage(0x0014, OnEraseBkgnd)     ; WM_ERASEBKGND
OnMessage(0x0200, OnMouseMove)      ; WM_MOUSEMOVE
OnMessage(0x0201, OnLButtonDown)
OnMessage(0x0202, OnLButtonUp)
OnMessage(0x0204, OnRButtonDown)
OnExit(OnScriptExit)

LoadLevel(G.unlocked)
Render()
G.last := A_TickCount
SetTimer(Tick, 33)
return

; ============================== HELPERS ======================================

ColStr(c) => Format("{:06X}", c)

Shade(c, f) {
    cr := Min(255, Round(((c >> 16) & 0xFF) * f))
    cg := Min(255, Round(((c >> 8) & 0xFF) * f))
    cb := Min(255, Round((c & 0xFF) * f))
    return (cr << 16) | (cg << 8) | cb
}

Ease(t) => (t < 0.5) ? 2 * t * t : 1 - ((-2 * t + 2) ** 2) / 2

DirDX(f) => (f = 0) ? 1 : (f = 2) ? -1 : 0
DirDY(f) => (f = 1) ? 1 : (f = 3) ? -1 : 0

Cell(x, y) {
    if (y < 1 || y > G.grid.Length)
        return ""
    row := G.grid[y]
    if (x < 1 || x > row.Length)
        return ""
    return row[x]
}

CurH() {
    c := Cell(G.px, G.py)
    return IsObject(c) ? c.h : 0
}

; ---- camera rotation --------------------------------------------------------
; Angles are in quarter turns clockwise.  G.view (0..3) is the stop the camera
; is at or heading for; G.va is the live, fractional angle while it swings.
; The game logic always works in GRID coordinates; only drawing goes through
; ToView().  The mapping is linear, so mid-animation coordinates rotate too.
SetAngle(q) {
    near := Round(q)
    G.va := q
    G.qv := Mod(Mod(near, 4) + 4, 4)       ; nearest stop: decides the drawing order
    G.vk := q - near                       ; how far past it we are, -0.5 .. 0.5
    if (G.vk = 0) {                        ; exact values keep settled views pixel-crisp
        G.vc := [1, 0, -1, 0][G.qv + 1]
        G.vs := [0, 1, 0, -1][G.qv + 1]
    } else {
        G.vc := Cos(q * PI / 2)
        G.vs := Sin(q * PI / 2)
    }
}

; grid -> view space, measured from the middle of the board
ToView(gx, gy, &vx, &vy) {
    u := gx - (G.cols + 1) / 2, w := gy - (G.rows + 1) / 2
    vx := u * G.vc - w * G.vs
    vy := u * G.vs + w * G.vc
}

; view cell (1-based, at the nearest stop) -> grid cell.  Drawing order only.
FromView(vx, vy, &gx, &gy) {
    switch G.qv {
        case 1:  gx := vy,              gy := G.rows + 1 - vx
        case 2:  gx := G.cols + 1 - vx, gy := G.rows + 1 - vy
        case 3:  gx := G.cols + 1 - vy, gy := vx
        default: gx := vx,              gy := vy
    }
}

; which back-to-front diagonal a grid position falls on at the nearest stop
DepthOf(gx, gy) {
    switch G.qv {
        case 1:  return G.rows + 1 - gy + gx
        case 2:  return G.cols + 1 - gx + G.rows + 1 - gy
        case 3:  return gy + G.cols + 1 - gx
        default: return gx + gy
    }
}

RotateView(dir) {
    from := G.va, x0 := G.ox, y0 := G.oy
    dest := (IsObject(G.turn) ? G.turn.a1 : from) + dir
    if (Abs(dest - from) > 2)              ; key held down: don't queue up endless turns
        return
    G.view := Mod(G.view + dir + 4, 4)
    SetAngle(dest)
    CenterBoard()                          ; find where the board will settle...
    G.turn := {a0: from, a1: dest, x0: x0, y0: y0, x1: G.ox, y1: G.oy, t: 0}
    StepTurn(0)                            ; ...then go back and swing there
}

StepTurn(dt) {
    a := G.turn
    a.t := Min(1, a.t + dt / 320)          ; 320 ms per turn
    if (a.t >= 1) {
        G.turn := ""
        SetAngle(G.view)
        G.ox := a.x1, G.oy := a.y1
        return
    }
    e := 1 - (1 - a.t) ** 3                ; quick start, soft landing
    SetAngle(a.a0 + (a.a1 - a.a0) * e)
    G.ox := a.x0 + (a.x1 - a.x0) * e
    G.oy := a.y0 + (a.y1 - a.y0) * e
}

Proj(gx, gy, gz) {
    ToView(gx, gy, &vx, &vy)
    return { x: G.ox + (vx - vy) * (G.tw / 2)
           , y: G.oy + (vx + vy) * (G.th / 2) - gz * G.tz }
}

; grid-space offset -> screen offset
ProjOff(ox, oy) {
    return { x: (ox - oy) * (G.tw / 2), y: (ox + oy) * (G.th / 2) }
}

; '.' = hole, '0'-'9' = height 0-9, 'a'-'z' = height 10-35 (for tall towers)
HeightOf(sym) {
    o := Ord(sym)
    if (o >= 48 && o <= 57)
        return o - 48
    if (o >= 97 && o <= 122)
        return o - 87
    return 0
}

InRect(x, y, r) => (x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h)

TrackY(t) => (t = "main") ? 456 : (t = "p1") ? 508 : 560

TrackLabel(t) => (t = "main") ? "MAIN" : StrUpper(t)

SlotRect(t, i) {
    return { x: TRACK_X + (i - 1) * (SLOT_W + SLOT_GAP), y: TrackY(t), w: SLOT_W, h: SLOT_W }
}

PalRect(i) {
    return { x: PAL_X + (i - 1) * (PAL_W + PAL_GAP), y: PAL_Y, w: PAL_W, h: PAL_W }
}

BuildButtons() {
    global BtnDefs, BtnRects
    BtnDefs := [ {id: "run",   w: 74}
               , {id: "step",  w: 62}
               , {id: "reset", w: 66}
               , {id: "speed", w: 104}
               , {id: "prev",  w: 34}
               , {id: "next",  w: 34}
               , {id: "help",  w: 34} ]
    total := 0
    for b in BtnDefs
        total += b.w
    total += (BtnDefs.Length - 1) * 8
    x := CW - 16 - total
    BtnRects := []
    for b in BtnDefs {
        BtnRects.Push({x: x, y: PAL_Y, w: b.w, h: PAL_W, id: b.id})
        x += b.w + 8
    }
    ; camera rotate buttons sit in the bottom-right corner of the board area
    by := PANEL_Y - 34 - 10
    BtnRects.Push({x: CW - 16 - 34 - 6 - 34, y: by, w: 34, h: 34, id: "rotl"})
    BtnRects.Push({x: CW - 16 - 34,          y: by, w: 34, h: 34, id: "rotr"})
    ; and the arrow checkbox in the bottom-left corner
    BtnRects.Push({x: 16, y: by, w: 106, h: 34, id: "arrow"})
}

BtnLabel(id) {
    switch id {
        case "run":   return G.running ? "Stop" : "Run"
        case "step":  return "Step"
        case "reset": return "Reset"
        case "speed": return "Speed: " SpeedName()
        case "prev":  return Chr(0x25C0)
        case "next":  return Chr(0x25B6)
        case "help":  return "?"
    }
    return ""
}

SpeedName() => (G.speed = 1) ? "Slow" : (G.speed = 2) ? "Normal" : "Fast"

Say(txt, kind := 0) {
    G.msg := txt, G.msgKind := kind
}

; ============================== SETTINGS =====================================

LoadSettings() {
    G.speed    := Integer(IniRead(IniFile, "Options",  "Speed",    2))
    G.unlocked := Integer(IniRead(IniFile, "Progress", "Unlocked", 1))
    G.unlocked := Max(1, Min(Levels.Length, G.unlocked))
    G.speed    := Max(1, Min(3, G.speed))
    G.showArrow := Integer(IniRead(IniFile, "Options", "ShowArrow", 1)) ? 1 : 0
    G.best := Map()
    Loop Levels.Length
        G.best[A_Index] := Integer(IniRead(IniFile, "Best", "L" A_Index, 0))

    ; If levels were added since the last run, the old "last level" is already
    ; solved but nothing after it was unlocked.  Open the next one now.
    while (G.unlocked < Levels.Length && G.best[G.unlocked] > 0)
        G.unlocked += 1
}

SaveSettings() {
    try {
        IniWrite(G.speed,    IniFile, "Options",  "Speed")
        IniWrite(G.showArrow, IniFile, "Options", "ShowArrow")
        IniWrite(G.unlocked, IniFile, "Progress", "Unlocked")
        for k, v in G.best {
            if (v > 0)
                IniWrite(v, IniFile, "Best", "L" k)
        }
    } catch as e {
        Say("Could not write LogicBot.ini: " e.Message, 2)
    }
}

ApplySpeed() {
    base := (G.speed = 1) ? 420 : (G.speed = 2) ? 240 : 130
    G.durMove  := base
    G.durTurn  := Round(base * 0.8)
    G.durJump  := Round(base * 1.15)
    G.durLight := Round(base * 0.7)
    G.durBump  := Round(base * 0.7)
}

; ============================== LEVEL LOAD ===================================

LoadLevel(n) {
    n := Max(1, Min(Levels.Length, n))
    L := Levels[n]
    G.level := n
    G.grid := []
    for y, rowStr in L.h {
        row := []
        litStr := L.lit[y]
        Loop StrLen(rowStr) {
            sym := SubStr(rowStr, A_Index, 1)
            lc  := SubStr(litStr, A_Index, 1)
            if (sym = ".")
                row.Push({e: false, h: 0, light: false, lit: false})
            else
                row.Push({e: true, h: HeightOf(sym), light: (lc = "*"), lit: false})
        }
        G.grid.Push(row)
    }
    G.rows := G.grid.Length
    G.cols := G.grid[1].Length
    G.limits := Map("main", L.lim[1], "p1", L.lim[2], "p2", L.lim[3])
    G.prog := Map("main", [], "p1", [], "p2", [])
    G.active := "main"
    G.help := false
    G.view := 0
    G.turn := ""
    ComputeLayout()
    ResetRun()
    Say(L.hint, 0)
}

ComputeLayout() {
    static availW := 880, availH := 318
    G.sc := 1.0
    G.tw := TW, G.th := TH, G.tz := TZ

    ; one scale that fits ALL four views, so rotating never resizes the board
    sc := 1.0
    Loop 4 {
        SetAngle(A_Index - 1)
        b := BoardBounds()
        if (b.w > availW)
            sc := Min(sc, availW / b.w)
        if (b.h > availH)
            sc := Min(sc, availH / b.h)
    }
    SetAngle(G.view)
    sc := Max(0.40, Min(1, sc))

    G.sc := sc
    G.tw := TW * sc, G.th := TH * sc, G.tz := TZ * sc
    CenterBoard()
}

CenterBoard() {
    b := BoardBounds()
    G.ox := BOARD_CX - (b.minx + b.maxx) / 2
    G.oy := BOARD_CY - (b.miny + b.maxy) / 2
}

BoardBounds() {
    minx := 99999, maxx := -99999, miny := 99999, maxy := -99999
    for y, row in G.grid {
        for x, c in row {
            if !c.e
                continue
            ToView(x, y, &vx, &vy)
            cx := (vx - vy) * (G.tw / 2)
            cy := (vx + vy) * (G.th / 2) - c.h * G.tz
            minx := Min(minx, cx - G.tw / 2), maxx := Max(maxx, cx + G.tw / 2)
            miny := Min(miny, cy - G.th / 2 - 54 * G.sc)          ; headroom for the bot
            maxy := Max(maxy, cy + G.th / 2 + c.h * G.tz + 16 * G.sc)
        }
    }
    return {minx: minx, maxx: maxx, miny: miny, maxy: maxy, w: maxx - minx, h: maxy - miny}
}

ResetRun() {
    L := Levels[G.level]
    G.px := L.sx, G.py := L.sy, G.pf := L.sf, G.bf := L.sf
    for y, row in G.grid
        for x, c in row
            c.lit := false
    G.stack := []
    G.running := false
    G.won := false
    G.celebrated := false
    G.steps := 0
    G.anim := ""
    G.hi := ""
}

; ============================== PROGRAM EDITING ==============================

TrackAvail(t) => (G.limits[t] > 0)

ProgLen() {
    n := 0
    for t in TRACKS
        n += G.prog[t].Length
    return n
}

EditGuard() {
    if (G.running || G.stack.Length > 0 || G.won) {
        ResetRun()
        Say("Board reset -- edit away.", 0)
    }
}

AppendIns(t, code) {
    if !TrackAvail(t) {
        Say(StrUpper(t) " is not available on this level.", 1)
        return
    }
    if (G.prog[t].Length >= G.limits[t]) {
        Say(TrackLabel(t) " is full (" G.limits[t] " slots).", 1)
        return
    }
    EditGuard()
    G.prog[t].Push(code)
}

InsertIns(t, idx, code) {
    if !TrackAvail(t)
        return false
    if (G.prog[t].Length >= G.limits[t]) {
        Say(TrackLabel(t) " is full (" G.limits[t] " slots).", 1)
        return false
    }
    EditGuard()
    idx := Max(1, Min(G.prog[t].Length + 1, idx))
    G.prog[t].InsertAt(idx, code)
    return true
}

RemoveIns(t, idx) {
    if (idx < 1 || idx > G.prog[t].Length)
        return ""
    EditGuard()
    return G.prog[t].RemoveAt(idx)
}

ClearTrack(t) {
    EditGuard()
    G.prog[t] := []
}

ClearAll() {
    EditGuard()
    for t in TRACKS
        G.prog[t] := []
    Say("All tracks cleared.", 0)
}

NextTrack() {
    i := 1
    for idx, t in TRACKS {
        if (t = G.active) {
            i := idx
            break
        }
    }
    Loop 3 {
        i := Mod(i, 3) + 1
        if TrackAvail(TRACKS[i]) {
            G.active := TRACKS[i]
            return
        }
    }
}

; ============================== INTERPRETER ==================================

StartRun() {
    if (G.prog["main"].Length = 0) {
        Say("MAIN is empty -- give the bot something to do.", 1)
        return
    }
    ResetRun()
    G.stack := [{prog: "main", pc: 1}]
    G.running := true
    Say("Running...", 0)
}

StopRun() {
    G.running := false
    Say("Stopped after " G.steps " steps.", 1)
}

SingleStep() {
    if (G.won || IsObject(G.anim))
        return
    if (G.stack.Length = 0) {
        if (G.prog["main"].Length = 0) {
            Say("MAIN is empty.", 1)
            return
        }
        ResetRun()
        G.stack := [{prog: "main", pc: 1}]
    }
    G.running := false
    StepOnce()
}

StepOnce() {
    spin := 0
    while (G.stack.Length > 0) {
        if (++spin > 1200) {
            Fail("That program loops without ever doing anything.")
            return
        }
        fr := G.stack[G.stack.Length]
        list := G.prog[fr.prog]

        if (fr.pc > list.Length) {
            G.stack.Pop()
            continue
        }

        ins := list[fr.pc]
        fr.pc += 1
        G.steps += 1
        G.hi := {prog: fr.prog, idx: fr.pc - 1}

        if (ins = "1" || ins = "2") {
            target := (ins = "1") ? "p1" : "p2"
            if (G.prog[target].Length = 0)
                continue
            if (fr.pc > list.Length)      ; tail call -- reuse the frame slot
                G.stack.Pop()
            if (G.stack.Length >= 400) {
                Fail("Stack overflow -- that recursion never returns.")
                return
            }
            G.stack.Push({prog: target, pc: 1})
            continue
        }

        ExecInstr(ins)
        return
    }
    Finish()
}

Fail(txt) {
    G.running := false
    G.stack := []
    Say(txt, 2)
}

Finish() {
    G.running := false
    if !G.won
        Say("Program finished, but " Remaining() " light(s) still dark.", 1)
}

Remaining() {
    n := 0
    for y, row in G.grid
        for x, c in row
            if (c.e && c.light && !c.lit)
                n += 1
    return n
}

TotalLights() {
    n := 0
    for y, row in G.grid
        for x, c in row
            if (c.e && c.light)
                n += 1
    return n
}

ExecInstr(ins) {
    switch ins {
        case "<":
            StartAnim({kind: "turn", f0: G.bf, f1: G.bf - 1, nf: Mod(G.pf + 3, 4)}, G.durTurn)
        case ">":
            StartAnim({kind: "turn", f0: G.bf, f1: G.bf + 1, nf: Mod(G.pf + 1, 4)}, G.durTurn)
        case "F":
            TryMove(false)
        case "^":
            TryMove(true)
        case "*":
            DoLight()
        default:
            StartAnim({kind: "bump"}, G.durBump)
    }
}

TryMove(isJump) {
    cur := Cell(G.px, G.py)
    if !IsObject(cur) {
        StartAnim({kind: "bump"}, G.durBump)
        return
    }
    nx := G.px + DirDX(G.pf), ny := G.py + DirDY(G.pf)
    tgt := Cell(nx, ny)
    if (!IsObject(tgt) || !tgt.e) {
        StartAnim({kind: "bump"}, G.durBump)
        return
    }
    if !isJump {
        if (tgt.h != cur.h) {
            StartAnim({kind: "bump"}, G.durBump)
            return
        }
        StartAnim({kind: "move", x0: G.px, y0: G.py, x1: nx, y1: ny, z0: cur.h, z1: tgt.h}, G.durMove)
        return
    }
    if (tgt.h = cur.h + 1) {
        StartAnim({kind: "hop", x0: G.px, y0: G.py, x1: nx, y1: ny, z0: cur.h, z1: tgt.h}, G.durJump)
    } else if (tgt.h < cur.h) {
        drop := cur.h - tgt.h
        StartAnim({kind: "fall", x0: G.px, y0: G.py, x1: nx, y1: ny, z0: cur.h, z1: tgt.h}
                , G.durJump + drop * 45)
    } else {
        StartAnim({kind: "bump"}, G.durBump)
    }
}

DoLight() {
    c := Cell(G.px, G.py)
    if (IsObject(c) && c.e && c.light) {
        c.lit := !c.lit
        if (c.lit && Remaining() = 0)
            WinLevel()
    }
    StartAnim({kind: "light"}, G.durLight)
}

WinLevel() {
    G.won := true
    G.running := false
    used := ProgLen()
    b := G.best[G.level]
    if (b = 0 || used < b)
        G.best[G.level] := used
    if (G.level + 1 > G.unlocked)
        G.unlocked := Min(Levels.Length, G.level + 1)
    SaveSettings()
}

; ============================== ANIMATION ====================================

StartAnim(a, dur) {
    a.t := 0
    a.dur := Max(30, dur)
    G.anim := a
}

CommitAnim() {
    a := G.anim
    G.anim := ""
    switch a.kind {
        case "move", "hop", "fall":
            G.px := a.x1, G.py := a.y1
        case "turn":
            G.pf := a.nf, G.bf := a.f1
        case "spin":
            G.bf := a.f1
    }
    if (G.won && !G.celebrated) {
        G.celebrated := true
        G.running := false
        G.hi := ""
        StartAnim({kind: "spin", f0: G.bf, f1: G.bf + 4}, 900)
    }
}

BotVisual() {
    vx := G.px, vy := G.py, vz := CurH(), vf := G.bf, sq := 0.0
    a := G.anim
    if IsObject(a) {
        t := a.t
        switch a.kind {
            case "move":
                e := Ease(t)
                vx := a.x0 + (a.x1 - a.x0) * e
                vy := a.y0 + (a.y1 - a.y0) * e
                vz := a.z0
            case "hop":
                vx := a.x0 + (a.x1 - a.x0) * t
                vy := a.y0 + (a.y1 - a.y0) * t
                vz := a.z0 + (a.z1 - a.z0) * t + 0.55 * Sin(PI * t)
            case "fall":
                ht := Ease(Min(1, t / 0.4))
                vx := a.x0 + (a.x1 - a.x0) * ht
                vy := a.y0 + (a.y1 - a.y0) * ht
                dz := Max(0, (t - 0.25) / 0.75)
                vz := a.z0 + (a.z1 - a.z0) * (dz * dz)
            case "bump":
                o := Sin(PI * t) * 0.22
                vx := G.px + DirDX(G.pf) * o
                vy := G.py + DirDY(G.pf) * o
            case "turn", "spin":
                vf := a.f0 + (a.f1 - a.f0) * Ease(t)
            case "light":
                sq := Sin(PI * t) * 0.35
        }
    } else {
        vz += Sin(A_TickCount / 420) * 0.035          ; idle bob
    }
    return {x: vx, y: vy, z: vz, f: vf, sq: sq}
}

; ============================== MAIN LOOP ====================================

Tick() {
    now := A_TickCount
    dt := now - G.last
    G.last := now
    if (dt > 120)
        dt := 120

    if IsObject(G.anim) {
        G.anim.t += dt / G.anim.dur
        if (G.anim.t >= 1) {
            G.anim.t := 1
            CommitAnim()
        }
    }
    if (!IsObject(G.anim) && G.running && !G.won)
        StepOnce()
    if IsObject(G.turn)
        StepTurn(dt)

    Render()
}

; ============================== RENDER =======================================

Render() {
    Cv.Fill(0, 0, CW, CH, COL_BG)
    DrawBoard()
    DrawHud()
    DrawPanel()
    if G.drag
        DrawDragGhost()
    if G.won
        DrawWinBanner()
    if G.help
        DrawHelp()
    Cv.Blit(GameHwnd)
}

DrawBoard() {
    ; painter's order runs back-to-front in VIEW space, then maps each view
    ; cell back to the grid cell that is sitting there under this rotation
    bot := BotVisual()
    dBot := Round(DepthOf(bot.x, bot.y))
    vCols := (G.qv & 1) ? G.rows : G.cols
    vRows := (G.qv & 1) ? G.cols : G.rows
    tc := TileCorners()
    maxD := G.cols + G.rows
    d := 2
    while (d <= maxD) {
        vx := 1
        while (vx <= vCols) {
            vy := d - vx
            if (vy >= 1 && vy <= vRows) {
                FromView(vx, vy, &gx, &gy)
                c := Cell(gx, gy)
                if (IsObject(c) && c.e)
                    DrawTile(gx, gy, c, tc)
            }
            vx += 1
        }
        if (d = dBot)
            DrawBot(bot)
        d += 1
    }
    if (dBot < 2 || dBot > maxD)
        DrawBot(bot)
    if G.showArrow
        DrawFacing(bot)                    ; last, so nothing can hide it
}

; screen offsets of a tile's corners from its center: [back, right, front, left].
; At a stop that's the usual diamond; mid-swing it's the same square, turned.
TileCorners() {
    a := G.vk * PI / 2
    c := Cos(a) / 2, s := Sin(a) / 2
    r := ProjOff(c + s, s - c), f := ProjOff(c - s, s + c)
    return [{x: -f.x, y: -f.y}, r, f, {x: -r.x, y: -r.y}]
}

; a tile outline (or a smaller copy of it, f < 1) centered on p
TileQuad(p, tc, f := 1) {
    q := []
    for o in tc
        q.Push([p.x + o.x * f, p.y + o.y * f])
    return q
}

DrawTile(gx, gy, c, tc) {
    p := Proj(gx, gy, c.h)
    dep := c.h * G.tz + 16 * G.sc

    if c.light {
        if c.lit {
            pulse := 0.88 + 0.12 * Round(5 * (0.5 + 0.5 * Sin(A_TickCount / 260))) / 5
            top := Shade(COL_LTOP_ON, pulse)
        } else {
            top := COL_LTOP_OFF
        }
    } else {
        top := COL_TOP
    }
    lft := Shade(top, 0.74 + 0.16 * G.vk)   ; light stays put while the board turns
    rgt := Shade(top, 0.58 + 0.16 * G.vk)
    edge := Shade(top, 0.45)

    q := TileQuad(p, tc)
    r := q[2], f := q[3], l := q[4]
    Cv.Poly([l, f, [f[1], f[2] + dep], [l[1], l[2] + dep]], lft, edge)
    Cv.Poly([f, r, [r[1], r[2] + dep], [f[1], f[2] + dep]], rgt, edge)
    Cv.Poly(q, top, edge)

    if c.light {
        inner := c.lit ? Shade(COL_LTOP_ON, 1.12) : Shade(COL_LTOP_OFF, 1.45)
        Cv.Poly(TileQuad(p, tc, 0.52), inner, Shade(inner, 0.7))
        if c.lit
            Cv.Poly(TileQuad(p, tc, 0.78), -1, 0xFFF3B0, 2)
    }
}

DrawBot(b) {
    p := Proj(b.x, b.y, b.z)
    k := Max(0.62, G.sc)                       ; sprite shrinks with the board, but not as fast
    ang := (b.f + G.va) * PI / 2                ; grid facing -> on-screen facing
    th := PI / 4 - ang                         ; 0 = facing the viewer, +/-PI = facing away

    sq := b.sq
    bodyH := 26 * k * (1 - sq * 0.5)
    bodyW := 22 * k * (1 + sq * 0.25)
    baseY := p.y - 3 * k

    Cv.Ellipse(p.x - 13 * k, baseY - 5 * k, 26 * k, 11 * k, 0x2E3A52, 0x1C2436)
    Cv.Round_(p.x - bodyW / 2, baseY - bodyH, bodyW, bodyH, 7 * k, COL_BOT_BODY, COL_BOT_EDGE)
    BotBand(p.x, baseY - bodyH * 0.82, bodyW / 2 - 1, bodyH * 0.6, th + PI, 0.95, COL_BOT_PACK)   ; backpack

    headY := baseY - bodyH - 17 * k
    Cv.Round_(p.x - 13 * k, headY, 26 * k, 18 * k, 6 * k, COL_BOT_HEAD, COL_BOT_EDGE)
    ; visor and eyes wrap round the head, so they slide as he turns.  The visor
    ; reaches far enough back that its edge still shows when he faces away.
    BotBand(p.x, headY + 5 * k, 13 * k, 9 * k, th, VISOR_HALF, COL_BOT_PACK)
    for side in [-EYE_SPREAD, EYE_SPREAD] {
        if (Cos(th + side) <= 0)               ; round the back of his head
            continue
        eyeW := Max(2, 4 * k * Cos(th + side))
        Cv.Fill(p.x + 12 * k * Sin(th + side) - eyeW / 2, headY + 7 * k, eyeW, 4 * k, 0x7BE8FF)
    }

    Cv.Line(p.x, headY, p.x, headY - 8 * k, COL_BOT_EDGE, 2)
    tipCol := G.running ? 0xFF7A45 : 0x9AA6BC
    Cv.Ellipse(p.x - 3 * k, headY - 12 * k, 6 * k, 6 * k, tipCol, -1)
}

; A patch painted on an upright cylinder (radius r, centered on cx), seen from
; the front.  th = which way the patch faces, half = half its width, in radians.
; Only the part on the near side is drawn.
BotBand(cx, y, r, h, th, half, col) {
    while (th > PI)
        th -= 2 * PI
    while (th < -PI)
        th += 2 * PI
    a := Max(th - half, -PI / 2), b := Min(th + half, PI / 2)
    if (b <= a)
        return
    x0 := cx + r * Sin(a), x1 := cx + r * Sin(b)
    if (x1 - x0 >= 1)
        Cv.Fill(x0, y, x1 - x0, h, col)
}

; Arrow hovering just ahead of the bot.  It points along the tiles, but its shape
; is drawn face-on: tilted flat like a tile, it gets too skewed to read.
DrawFacing(b) {
    p := Proj(b.x, b.y, b.z)
    k := Max(0.62, G.sc)
    ang := (b.f + G.va) * PI / 2
    o := ProjOff(Cos(ang), Sin(ang))
    n := Sqrt(o.x * o.x + o.y * o.y)
    ux := o.x / n * k, uy := o.y / n * k
    pts := []
    ; [ahead, sideways] in pixels: tail, shaft, barb, tip, barb, shaft, tail
    for q in [[15, -3], [26, -3], [26, -9], [40, 0], [26, 9], [26, 3], [15, 3]]
        pts.Push([p.x + ux * q[1] - uy * q[2], p.y + uy * q[1] + ux * q[2]])
    Cv.Poly(pts, COL_ARROW, COL_ARROWEDGE, (k < 0.8) ? 1 : 2)
}

DrawHud() {
    L := Levels[G.level]
    Cv.Txt("Level " G.level "/" Levels.Length "  " Chr(0x2022) "  " L.name
         , 16, 10, 500, 24, COL_TEXT, 15, 700, 0x24)

    lit := TotalLights() - Remaining()
    right := "Lights " lit "/" TotalLights() "     Steps " G.steps
    b := G.best[G.level]
    bs := (b > 0) ? b : Chr(0x2013)
    right := right "     Best " bs
    Cv.Txt(right, CW - 436, 12, 420, 22, COL_DIM, 12, 400, 0x22)

    if (G.msg != "") {
        col := (G.msgKind = 0) ? COL_DIM : (G.msgKind = 1) ? COL_WARN : 0xF07A7A
        Cv.Txt(G.msg, 16, 34, CW - 32, 20, col, 11, 400, 0x24)
    }
}

DrawPanel() {
    Cv.Fill(0, PANEL_Y, CW, CH - PANEL_Y, COL_PANEL)
    Cv.Fill(0, PANEL_Y, CW, 1, 0x3A4258)

    ; ---- palette
    for i, code in CODES {
        r := PalRect(i)
        avail := true
        if (code = "1")
            avail := TrackAvail("p1")
        else if (code = "2")
            avail := TrackAvail("p2")
        hot := IsObject(G.hover) && G.hover.kind = "pal" && G.hover.idx = i
        DrawInsTile(code, r.x, r.y, r.w, r.h, avail, hot)
    }

    ; ---- buttons
    for r in BtnRects {
        hot := IsObject(G.hover) && G.hover.kind = "btn" && G.hover.id = r.id
        if (r.id = "arrow") {
            DrawCheck(r, "Show arrow", G.showArrow, hot)
            continue
        }
        on := (r.id = "run" && G.running)
        bg := on ? 0x8A4040 : (hot ? 0x39415A : 0x2F3648)
        Cv.Round_(r.x, r.y, r.w, r.h, 7, bg, 0x475070)
        if (r.id = "rotl" || r.id = "rotr")
            RotGlyph(r.x + r.w / 2, r.y + r.h / 2, (r.id = "rotr") ? 1 : -1, COL_TEXT)
        else
            Cv.Txt(BtnLabel(r.id), r.x, r.y, r.w, r.h, COL_TEXT, 11, 600)
    }

    ; ---- tracks
    for t in TRACKS
        DrawTrack(t)

    ; ---- footer
    dot := "   " Chr(0x2022) "   "
    ftr := "Click or drag icons into the slots" dot "Enter = Run" dot "Space = Step"
    ftr := ftr dot "Esc = Reset" dot "Tab = next track" dot "Q / E = rotate view" dot "F1 = help"
    if (IsObject(G.hover) && G.hover.kind = "pal")
        ftr := INSNAME[G.hover.code]
    else if (IsObject(G.hover) && G.hover.kind = "btn" && (G.hover.id = "rotl" || G.hover.id = "rotr"))
        ftr := "ROTATE VIEW  -  quarter turn " ((G.hover.id = "rotr") ? "clockwise (E)" : "counter-clockwise (Q)")
             . ".  Camera only; the program is unaffected."
    else if (IsObject(G.hover) && G.hover.kind = "btn" && G.hover.id = "arrow")
        ftr := "SHOW ARROW  -  show or hide the orange arrow that points the way the bot is facing"
    Cv.Txt(ftr, 16, CH - 30, CW - 32, 20, 0x6E7791, 11, 400, 0x24)
}

DrawCheck(r, label, checked, hot) {
    y := r.y + (r.h - 16) / 2
    Cv.Round_(r.x, y, 16, 16, 3, hot ? 0x39415A : 0x2F3648, hot ? COL_ACCENT : 0x475070)
    if checked {
        Cv.Line(r.x + 4, y + 8, r.x + 7, y + 11, COL_ACCENT, 2)
        Cv.Line(r.x + 7, y + 11, r.x + 12, y + 4, COL_ACCENT, 2)
    }
    Cv.Txt(label, r.x + 23, r.y, r.w - 23, r.h, hot ? COL_TEXT : COL_DIM, 11, 600, 0x24)
}

DrawTrack(t) {
    y := TrackY(t)
    lim := G.limits[t]
    isActive := (G.active = t)

    lblCol := lim = 0 ? 0x555D74 : (isActive ? COL_ACCENT : COL_DIM)
    Cv.Txt(TrackLabel(t), 16, y, 64, SLOT_W, lblCol, 13, 700, 0x24)

    if (lim = 0) {
        Cv.Round_(TRACK_X, y + 14, 260, 16, 6, 0x272D3D, 0x333A4D)
        Cv.Txt("not available on this level", TRACK_X + 10, y + 12, 240, 20, 0x555D74, 10, 400, 0x24)
        return
    }

    if isActive
        Cv.Round_(TRACK_X - 6, y - 5, lim * (SLOT_W + SLOT_GAP) + 8, SLOT_W + 10, 8, -1, COL_ACCENT)

    list := G.prog[t]
    Loop lim {
        i := A_Index
        r := SlotRect(t, i)
        hot := IsObject(G.hover) && G.hover.kind = "slot" && G.hover.track = t && G.hover.idx = i
        if (i <= list.Length) {
            exec := IsObject(G.hi) && G.hi.prog = t && G.hi.idx = i
            DrawInsTile(list[i], r.x, r.y, r.w, r.h, true, hot, exec)
        } else {
            Cv.Round_(r.x, r.y, r.w, r.h, 7, hot ? 0x353D52 : COL_SLOT, COL_SLOTEDGE)
        }
    }

    Cv.Txt(list.Length "/" lim, TRACK_X + lim * (SLOT_W + SLOT_GAP) + 10, y, 60, SLOT_W
         , (list.Length = lim) ? COL_WARN : 0x6E7791, 11, 600, 0x24)
}

DrawInsTile(code, x, y, w, h, avail := true, hot := false, exec := false) {
    base := INSCOL[code]
    if !avail
        base := Shade(base, 0.35)
    else if hot
        base := Shade(base, 1.15)
    Cv.Round_(x, y, w, h, 7, base, Shade(base, 0.6))
    if avail
        Cv.Round_(x + 2, y + 2, w - 4, (h - 4) / 2, 5, Shade(base, 1.18), -1)
    ink := avail ? 0x1A2030 : 0x3A4054
    DrawGlyph(code, x + w / 2, y + h / 2, ink)
    if exec {
        Cv.Round_(x - 3, y - 3, w + 6, h + 6, 9, -1, 0xFFF3B0, 2)
        Cv.Poly([[x + w / 2, y - 7], [x + w / 2 - 5, y - 14], [x + w / 2 + 5, y - 14]], 0xFFF3B0, -1)
    }
}

DrawGlyph(code, cx, cy, ink) {
    switch code {
        case "F":
            Cv.Poly([[cx, cy - 12], [cx - 9, cy - 1], [cx + 9, cy - 1]], ink, -1)
            Cv.Rect(cx - 3.5, cy - 2, 7, 13, ink, -1)
        case "<":
            TurnGlyph(cx, cy, -1, ink)
        case ">":
            TurnGlyph(cx, cy, 1, ink)
        case "^":
            Cv.Poly([[cx, cy - 14], [cx - 8, cy - 5], [cx + 8, cy - 5]], ink, -1)
            Cv.Rect(cx - 3, cy - 6, 6, 7, ink, -1)
            Cv.Rect(cx - 13, cy + 8, 12, 5, ink, -1)
            Cv.Rect(cx + 1, cy + 3, 12, 5, ink, -1)
        case "*":
            Cv.Ellipse(cx - 7, cy - 10, 14, 14, ink, -1)
            Cv.Rect(cx - 4, cy + 4, 8, 4, ink, -1)
            Cv.Rect(cx - 3, cy + 9, 6, 3, ink, -1)
            Cv.Line(cx - 13, cy - 3, cx - 10, cy - 3, ink, 2)
            Cv.Line(cx + 10, cy - 3, cx + 13, cy - 3, ink, 2)
            Cv.Line(cx - 11, cy - 12, cx - 9, cy - 10, ink, 2)
            Cv.Line(cx + 9, cy - 10, cx + 11, cy - 12, ink, 2)
            Cv.Line(cx, cy - 16, cx, cy - 13, ink, 2)
        case "1", "2":
            Cv.Txt("P" code, cx - 22, cy - 12, 44, 24, ink, 15, 700)
    }
}

TurnGlyph(cx, cy, sign, ink) {
    Cv.Rect(cx - 3, cy - 2, 6, 14, ink, -1)                       ; stem
    if (sign < 0)
        Cv.Rect(cx - 8, cy - 2, 11, 6, ink, -1)
    else
        Cv.Rect(cx - 3, cy - 2, 11, 6, ink, -1)
    Cv.Poly([[cx + sign * 15, cy + 1], [cx + sign * 7, cy - 7], [cx + sign * 7, cy + 9]], ink, -1)
}

; curved arrow, drawn with GDI so it doesn't depend on font glyph coverage.
; sign = 1 clockwise, -1 counter-clockwise (mirror image).
RotGlyph(cx, cy, sign, ink) {
    r := 8, n := 12
    a0 := -PI * 0.85, a1 := PI * 0.55
    px := 0, py := 0
    Loop n + 1 {
        a := a0 + (a1 - a0) * (A_Index - 1) / n
        x := cx + sign * r * Cos(a), y := cy + r * Sin(a)
        if (A_Index > 1)
            Cv.Line(px, py, x, y, ink, 2)
        px := x, py := y
    }
    tx := -Sin(a1), ty := Cos(a1)          ; direction of travel at the arc's end
    nx := Cos(a1),  ny := Sin(a1)          ; outward normal
    ex := cx + sign * r * nx, ey := cy + r * ny
    Cv.Poly([[ex + sign * tx * 6, ey + ty * 6]
           , [ex + sign * (nx * 5 - tx), ey + ny * 5 - ty]
           , [ex - sign * (nx * 5 + tx), ey - ny * 5 - ty]], ink, -1)
}

DrawDragGhost() {
    if !IsObject(G.press)
        return
    DrawInsTile(G.press.code, G.mx - 22, G.my - 22, 44, 44, true, true)
}

DrawWinBanner() {
    x := 190, y := 120, w := CW - 380, h := 116
    Cv.Round_(x, y, w, h, 12, 0x22314A, COL_GOOD, 2)
    Cv.Txt("LEVEL COMPLETE", x, y + 14, w, 30, COL_GOOD, 20, 700)
    used := ProgLen()
    b := G.best[G.level]
    plural := (used = 1) ? "" : "s"
    line := used " instruction" plural " used"
    if (b > 0 && b < used)
        line .= "     (your best: " b ")"
    else if (b = used)
        line .= "     -- your best yet"
    Cv.Txt(line, x, y + 48, w, 22, COL_TEXT, 12)
    nxt := (G.level < Levels.Length) ? "Press Enter for the next level" : "That was the last level. Nice work."
    Cv.Txt(nxt, x, y + 76, w, 22, COL_DIM, 11)
}

DrawHelp() {
    x := 60, y := 34, w := CW - 120, h := 336
    Cv.Round_(x, y, w, h, 12, 0x1D2434, COL_ACCENT, 2)
    Cv.Txt("How LogicBot works", x, y + 10, w, 26, COL_TEXT, 17, 700)
    Cv.Fill(x + 20, y + 42, w - 40, 1, 0x37415C)

    cy := y + 50
    boxH := h - 50 - 28
    lines := HelpLines()
    lineH := 17
    contentH := lines.Length * lineH
    G.helpMax := Max(0, contentH - boxH)
    G.helpScroll := Max(0, Min(G.helpMax, G.helpScroll))

    Cv.Clip(x + 3, cy, w - 3, boxH)
    ty := cy - G.helpScroll
    for ln in lines {
        if (ty > cy - lineH && ty < cy + boxH) {
            if (SubStr(ln, 1, 1) = "#")
                Cv.Txt(SubStr(ln, 2), x + 26, ty, w - 60, lineH, COL_ACCENT, 12, 700, 0x24)
            else
                Cv.Txt(ln, x + 26, ty, w - 60, lineH, 0xC7CEDF, 11, 400, 0x24)
        }
        ty += lineH
    }
    Cv.ClipOff()

    if (G.helpMax > 0) {
        tx := x + w - 16
        Cv.Round_(tx, cy, 6, boxH, 3, 0x2A3348, -1)
        thumbH := Max(26, boxH * boxH / contentH)
        thumbY := cy + (boxH - thumbH) * (G.helpScroll / G.helpMax)
        Cv.Round_(tx, thumbY, 6, thumbH, 3, COL_ACCENT, -1)
    }

    Cv.Fill(x + 20, y + h - 30, w - 40, 1, 0x37415C)
    Cv.Txt("Mouse wheel / Up / Down / PgUp / PgDn to scroll     F1 or click to close"
         , x, y + h - 26, w, 22, COL_DIM, 10)
}

HelpScroll(d) {
    G.helpScroll := Max(0, Min(G.helpMax, G.helpScroll + d))
}

HelpLines() {
    return [
      "#THE INSTRUCTIONS"
    , "Forward     walks one tile -- only onto a tile at the SAME height."
    , "Turn L / R  rotates 90 degrees in place. Nothing else moves."
    , "Jump        hops UP exactly one level, or DROPS DOWN any number of levels."
    , "            Jumping onto the same height does nothing -- that is what Forward is for."
    , "Light       toggles the lamp on the tile you are standing on."
    , "P1 / P2     runs that procedure. A procedure is allowed to call itself."
    , ""
    , "#TWO RULES WORTH EXPLOITING"
    , "An impossible move is harmless. The bot bumps, loses the step, and carries on,"
    , "so a program that runs off the end of a staircase is still a valid program."
    , ""
    , "The level ends the INSTANT the last lamp lights, mid-instruction if need be."
    , "That means runaway recursion is a solution, not a bug: P1 = Light, Forward, P1"
    , "will walk a corridor of any length and stop itself on the final lamp."
    , ""
    , "#PROCEDURES"
    , "MAIN is deliberately short. When a pattern repeats, put the pattern in P1 and"
    , "call it. When the calls themselves repeat, put those in P2 and call P2 from MAIN."
    , "A recursive procedure never returns, so anything after the self-call is dead code."
    , "A procedure that does not call itself returns normally and can be reused freely --"
    , "the same P1 can light a row travelling east and again travelling west."
    , ""
    , "#MOUSE"
    , "Click an icon to append it to the active track, or drag it into a specific slot."
    , "Drag a slot to reorder it, or onto another track to move it there."
    , "Drag a slot off the tracks to delete it. Click a filled slot to delete it."
    , "Click an empty slot to make that track active. Right-click a track to clear it."
    , ""
    , "#KEYS"
    , "F / Up ...... Forward           Enter ....... Run / Stop"
    , "A / Left .... Turn Left         Space ....... Single step"
    , "D / Right ... Turn Right        Esc ......... Stop and reset the board"
    , "J ........... Jump              Backspace ... delete last instruction"
    , "L ........... Light             Delete ...... clear the active track"
    , "1 / 2 ....... call P1 / P2      Ctrl+R ...... clear ALL tracks"
    , "Tab ......... next track        Ctrl+S ...... cycle speed"
    , "N / P ....... next / prev level F1 .......... this screen"
    , "Q / E ....... rotate view CCW / CW"
    , ""
    , "#VIEW"
    , "Tall columns can hide tiles behind them. Q / E (or the curved-arrow buttons at"
    , "the bottom-right of the board) turn the camera a quarter turn at a time."
    , "Only the camera moves -- your program, the bot's facing and any run in progress"
    , "are unaffected, so it is safe to rotate mid-run. Each level opens in its default view."
    , "The orange arrow points the way the bot is facing. Untick Show arrow to hide it."
    , ""
    , "#PROGRESS"
    , "Settings, the highest level reached, and your best instruction count per level are"
    , "kept in LogicBot.ini next to the script. Delete it to start over."
    ]
}

; ============================== HIT TESTING ==================================

HitTest(x, y) {
    for i, code in CODES {
        r := PalRect(i)
        if InRect(x, y, r)
            return {kind: "pal", idx: i, code: code}
    }
    for r in BtnRects {
        if InRect(x, y, r)
            return {kind: "btn", id: r.id}
    }
    for t in TRACKS {
        lim := G.limits[t]
        if (lim = 0)
            continue
        Loop lim {
            r := SlotRect(t, A_Index)
            if InRect(x, y, r)
                return {kind: "slot", track: t, idx: A_Index}
        }
    }
    return ""
}

; ============================== MOUSE ========================================

MouseXY(lParam, &x, &y) {
    x := lParam & 0xFFFF
    y := (lParam >> 16) & 0xFFFF
    if (x > 0x7FFF)
        x -= 0x10000
    if (y > 0x7FFF)
        y -= 0x10000
}

OnEraseBkgnd(wParam, lParam, msg, hwnd) {
    if (hwnd = GameHwnd)
        return 1
}

OnMouseMove(wParam, lParam, msg, hwnd) {
    if (hwnd != GameHwnd)
        return
    MouseXY(lParam, &x, &y)
    G.mx := x, G.my := y
    G.hover := HitTest(x, y)
    if (IsObject(G.press) && !G.drag) {
        if (Abs(x - G.press.dx) > 4 || Abs(y - G.press.dy) > 4)
            G.drag := true
    }
}

OnLButtonDown(wParam, lParam, msg, hwnd) {
    if (hwnd != GameHwnd)
        return
    MouseXY(lParam, &x, &y)
    G.mx := x, G.my := y

    if G.help {
        G.help := false
        return
    }

    h := HitTest(x, y)
    G.press := "", G.drag := false
    if !IsObject(h)
        return

    if (h.kind = "pal") {
        avail := (h.code = "1") ? TrackAvail("p1") : (h.code = "2") ? TrackAvail("p2") : true
        if !avail {
            Say("That procedure is not available on this level.", 1)
            return
        }
        G.press := {src: "pal", code: h.code, dx: x, dy: y}
        DllCall("SetCapture", "Ptr", GameHwnd)
        return
    }

    if (h.kind = "slot") {
        list := G.prog[h.track]
        if (h.idx <= list.Length) {
            G.press := {src: "slot", track: h.track, idx: h.idx, code: list[h.idx], dx: x, dy: y}
            DllCall("SetCapture", "Ptr", GameHwnd)
        } else {
            G.active := h.track
        }
        return
    }

    if (h.kind = "btn")
        DoButton(h.id)
}

OnLButtonUp(wParam, lParam, msg, hwnd) {
    if (hwnd != GameHwnd)
        return
    MouseXY(lParam, &x, &y)
    G.mx := x, G.my := y
    p := G.press
    G.press := ""
    if IsObject(p)
        DllCall("ReleaseCapture")
    if !IsObject(p)
        return

    if !G.drag {
        ; plain click
        if (p.src = "pal")
            AppendIns(G.active, p.code)
        else
            RemoveIns(p.track, p.idx), G.active := p.track
        G.drag := false
        return
    }

    G.drag := false
    h := HitTest(x, y)

    if (!IsObject(h) || h.kind != "slot") {
        if (p.src = "slot") {
            RemoveIns(p.track, p.idx)
            Say("Instruction removed.", 0)
        }
        return
    }

    if !TrackAvail(h.track)
        return
    G.active := h.track

    if (p.src = "pal") {
        InsertIns(h.track, h.idx, p.code)
        return
    }

    ; moving an existing instruction
    if (p.track = h.track) {
        code := RemoveIns(p.track, p.idx)
        if (code = "")
            return
        tgt := h.idx
        if (tgt > p.idx)
            tgt -= 1
        G.prog[h.track].InsertAt(Max(1, Min(G.prog[h.track].Length + 1, tgt)), code)
    } else {
        if (G.prog[h.track].Length >= G.limits[h.track]) {
            Say(TrackLabel(h.track) " is full (" G.limits[h.track] " slots).", 1)
            return
        }
        code := RemoveIns(p.track, p.idx)
        if (code = "")
            return
        InsertIns(h.track, h.idx, code)
    }
}

OnRButtonDown(wParam, lParam, msg, hwnd) {
    if (hwnd != GameHwnd)
        return
    MouseXY(lParam, &x, &y)
    h := HitTest(x, y)
    if (IsObject(h) && h.kind = "slot" && TrackAvail(h.track)) {
        ClearTrack(h.track)
        G.active := h.track
        Say(TrackLabel(h.track) " cleared.", 0)
    }
}

DoButton(id) {
    switch id {
        case "run":
            if G.running
                StopRun()
            else if G.won
                GoLevel(G.level + 1)
            else
                StartRun()
        case "step":  SingleStep()
        case "reset": ResetRun(), Say("Board reset.", 0)
        case "speed": G.speed := Mod(G.speed, 3) + 1, ApplySpeed(), SaveSettings()
        case "prev":  GoLevel(G.level - 1)
        case "next":  GoLevel(G.level + 1)
        case "help":  G.help := !G.help, G.helpScroll := 0
        case "rotl":  RotateView(-1)
        case "rotr":  RotateView(1)
        case "arrow": G.showArrow := !G.showArrow, SaveSettings()
    }
}

GoLevel(n) {
    if (n < 1) {
        Say("That's the first level.", 1)
        return
    }
    if (n > Levels.Length) {
        Say("That was the last level -- more can be added to the Levels array.", 0)
        return
    }
    if (n > G.unlocked) {
        Say("Level " n " is still locked. Finish this one first.", 1)
        return
    }
    LoadLevel(n)
}

; ============================== EXIT =========================================

OnGuiClose(*) {
    ExitApp()
}

OnGuiEscape(*) {
    ; Escape is handled as "reset" by the hotkey below.  Returning non-zero
    ; keeps the Gui from hiding itself.
    return 1
}

OnScriptExit(*) {
    SetTimer(Tick, 0)
    try SaveSettings()
    try Cv.Dispose()
}

; ============================== HOTKEYS ======================================

#HotIf WinActive("ahk_id " GameHwnd)

Enter::
NumpadEnter:: {
    if G.won
        GoLevel(G.level + 1)
    else if G.running
        StopRun()
    else
        StartRun()
}

Space::SingleStep()

Escape:: {
    ResetRun()
    Say("Board reset.", 0)
}

f::AppendIns(G.active, "F")

Up:: {
    if G.help
        HelpScroll(-40)
    else
        AppendIns(G.active, "F")
}

Down:: {
    if G.help
        HelpScroll(40)
}

PgUp:: {
    if G.help
        HelpScroll(-200)
}

PgDn:: {
    if G.help
        HelpScroll(200)
}

WheelUp:: {
    if G.help
        HelpScroll(-60)
}

WheelDown:: {
    if G.help
        HelpScroll(60)
}

a::
Left::AppendIns(G.active, "<")

d::
Right::AppendIns(G.active, ">")

j::AppendIns(G.active, "^")
l::AppendIns(G.active, "*")
1::AppendIns(G.active, "1")
2::AppendIns(G.active, "2")

BackSpace:: {
    list := G.prog[G.active]
    if (list.Length > 0)
        RemoveIns(G.active, list.Length)
}

Delete:: {
    ClearTrack(G.active)
    Say(TrackLabel(G.active) " cleared.", 0)
}

Tab::NextTrack()

q::RotateView(-1)
e::RotateView(1)

n::GoLevel(G.level + 1)
p::GoLevel(G.level - 1)

^r::ClearAll()
^s:: {
    G.speed := Mod(G.speed, 3) + 1
    ApplySpeed()
    SaveSettings()
    Say("Speed: " SpeedName(), 0)
}

F1:: {
    G.help := !G.help
    G.helpScroll := 0
}

#HotIf
