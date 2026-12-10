; YJDEFS.INC - constants shared by the YIJIAN modules.

; Board: a 16 x 14 mailbox with a border of off-board squares.
; square = (rank + 2) * 16 + file + 2.  Rank 0 is Red's back rank and
; file 0 is Red's left-hand file (ICCS file a), so a0 = 22H and i9 = 0BAH.
FIRST_SQ    EQU 22H
END_SQ      EQU 0BBH            ; one past the last square
BOARD_BYTES EQU 224
OFFBOARD    EQU 0FFH
NO_SQ       EQU 0               ; "no square" in the UI variables

; Piece codes: bits 0-2 = kind, bit 3 set for Black.
P_KING      EQU 1
P_ADVISOR   EQU 2
P_ELEPHANT  EQU 3
P_HORSE     EQU 4
P_ROOK      EQU 5
P_CANNON    EQU 6
P_PAWN      EQU 7
BLACK       EQU 8

; SQFLAGS bits
SQ_ON       EQU 01H
SQ_RPALACE  EQU 02H
SQ_BPALACE  EQU 04H
SQ_RHALF    EQU 08H             ; ranks 0-4, Red's side of the river
SQ_BHALF    EQU 10H             ; ranks 5-9

MAX_PLY     EQU 400             ; moves kept for undo

; GAME_STATUS results for the side to move
ST_PLAY     EQU 0
ST_CHECK    EQU 1
ST_MATE     EQU 2               ; checkmated
ST_RED_LONG EQU 4               ; Red loses by perpetual check
ST_BLK_LONG EQU 5               ; Black loses by perpetual check
ST_STALE    EQU 3               ; no legal move while not in check

; Scan codes of the board keys (make codes; release = code OR 80H)
HOTKEY      EQU 58H             ; F12
K_ESC       EQU 01H
K_BACKSPACE EQU 0EH
K_ENTER     EQU 1CH
K_SPACE     EQU 39H
K_S         EQU 1FH
K_D         EQU 20H
SCR_BOOK    EQU 5
SCR_SLOT    EQU 6
SCR_PUZZLE  EQU 7                   ; list of endgame challenges
SLOT_BYTES  EQU 2+2*MAX_PLY
BOOK_BYTES  EQU 3*SLOT_BYTES
RECORD_BYTES EQU BOOK_BYTES+2          ; saved on disk: the slots, then PZ_DONE
K_U         EQU 16H
K_N         EQU 31H
K_M         EQU 32H
K_T         EQU 14H
K_R         EQU 13H
K_UP        EQU 48H
K_DOWN      EQU 50H
K_LEFT      EQU 4BH
K_RIGHT     EQU 4DH

; Clickable buttons in the side panel: 1 undo, 2 menu, 3 sandbox (enter
; or leave), 4 cancel, 5 hide
BTN_COUNT   EQU 5
BTN_SANDBOX EQU 3

; Mouse driver event bits (AX of the event handler)
EV_MOVE     EQU 01H                 ; pointer moved
EV_LEFT     EQU 02H                 ; left button pressed
EV_RIGHT    EQU 08H                 ; right button pressed

; What the pop-up shows (SCREEN in YJMENU.ASM)
SCR_GAME    EQU 0                   ; board and side panel
SCR_MENU    EQU 1                   ; main menu
SCR_MODES   EQU 2                   ; list of game modes
SCR_HELP    EQU 3                   ; keys and mouse buttons
SCR_AI      EQU 4                   ; level and side against the computer

; Game modes, one line each in the mode list; all four can be played.
; The sandbox is not a mode: it is entered from the board of any mode.
MODE_TWO    EQU 0                   ; two players at one keyboard
MODE_AI     EQU 1                   ; against the computer (YJAI.ASM)
MODE_REPLAY EQU 2                   ; replay a saved game (YJBOOK.INC)
MODE_PUZZLE EQU 3                   ; endgame challenges (YJPUZ.INC)
MODE_COUNT  EQU 4

; Palette entries (the colours themselves are in PALETTE, YJDRAW.ASM)
C_WOOD      EQU 1
C_LINE      EQU 2
C_FACE      EQU 3
C_RED       EQU 4
C_INK       EQU 5
C_EDGE      EQU 6
C_SEL       EQU 7
C_HINT      EQU 8
C_LAST      EQU 9
C_PANEL     EQU 10
C_TEXT      EQU 11
C_DIM       EQU 12
C_CHECK     EQU 13
C_GOLD      EQU 14
C_POINTER   EQU 15                  ; the mouse driver draws its arrow in 15
C_FACE_SEL  EQU 16
C_FACE_HIT  EQU 17
C_FACE_CHK  EQU 18
C_BTN       EQU 19
C_BTN_HOT   EQU 20
C_RTEXT     EQU 21
C_SOON      EQU 22                  ; tag of a reserved mode
C_OFF       EQU 23                  ; label of an item that cannot be used now
C_TRY       EQU 24                  ; sandbox title and trial move count

; Text strings: 01H-7EH = ASCII drawn with the 8x16 ROM font,
; GLYPH_TAG + n = glyph n of YJFONT (n < 128),
; GLYPH_X, n = glyph n for n = 128-255, 00H = end of string.
GLYPH_TAG   EQU 80H
GLYPH_X     EQU 7FH
