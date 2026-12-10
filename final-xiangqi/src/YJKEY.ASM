; YJKEY.ASM - resident part of YIJIAN: the keyboard (INT 09H) and timer
; (INT 1CH) handlers, the game controller behind the pop-up board, the
; PC-speaker sounds, the chess clock and a far API for the installer and
; for tests.
;
; F12 at a text-mode DOS prompt saves the 80x25 text screen, switches to
; VGA mode 13H and shows the board, or the main menu while no game has been
; started (YJMENU.ASM).  While it is up every key goes to it and never
; reaches DOS, and the mouse works it too (YJMOUSE.ASM).  F12 again
; restores text mode, the screen, the cursor and the mouse; the game stays
; in memory.
;
; T on the board opens the sandbox: to look for ideas during a game, the
; player tries out moves for both sides from the position on the board,
; takes them back (U) or returns to the starting position (R); T again
; leaves it and the game is exactly as it was.  That is thinking time, so
; the clock of the side to move in the game keeps running.  Trial moves
; simply go on the move history after the game's own moves, so leaving is
; taking them all back.
;
; Against the computer (YJAI.ASM) the timer handler makes the computer's
; move about half a second after its turn has come, so the player sees
; their own move first.  It waits while the board is hidden or a menu is
; up.  Undo takes back the computer's reply and the player's move
; together; the sandbox opens only on the player's turn.
;
; Endgame challenges (YJPUZ.INC) use the same turns: the player takes Red,
; the computer defends Black, and R starts the level again.
    INCLUDE YJDEFS.INC
    INCLUDE YJGLYPH.INC

START_CURSOR EQU 49H                ; h2, Red's right-hand cannon
GUARD_TICKS EQU 18                  ; about 1 s, longer than the typematic delay
AI_DELAY    EQU 9                   ; ticks before the computer moves, 0.5 s

RESSEG SEGMENT PARA PUBLIC 'RES'
    ASSUME CS:RESSEG,DS:RESSEG
    EXTRN BOARD:BYTE,SQFLAGS:BYTE,SIDE:BYTE,KING_SQ:BYTE,PLY:WORD
    EXTRN RULE_INIT:NEAR,NEW_GAME:NEAR,LOAD_FEN:NEAR,WRITE_FEN:NEAR
    EXTRN GEN_LEGAL:NEAR,MAKE_MOVE:NEAR,UNMAKE_MOVE:NEAR
    EXTRN GAME_STATUS:NEAR,MOVE_NOTE:NEAR
    EXTRN DRAW_ALL:NEAR,REDRAW_SQ:NEAR,CURSOR_SHOW:NEAR,CURSOR_HIDE:NEAR
    EXTRN IS_HINT:NEAR,DRAW_TURN:NEAR,DRAW_NOTE:NEAR,DRAW_STATUS:NEAR
    EXTRN DRAW_CLOCK:NEAR,DRAW_PZ_ROWS:NEAR
    EXTRN MOUSE_SAVE:NEAR,MOUSE_ATTACH:NEAR,MOUSE_DETACH:NEAR
    EXTRN MOUSE_RESTORE:NEAR,MOUSE_HIDE:NEAR,MOUSE_SHOW:NEAR
    EXTRN SCREEN:BYTE,GAME_ON:BYTE,GAME_MODE:BYTE
    EXTRN POPUP_SCREEN:NEAR,OPEN_MENU:NEAR,MENU_KEY:NEAR,REDRAW_SCREEN:NEAR
    EXTRN AI_CHOOSE:NEAR,AI_LEVEL:BYTE,AI_SIDE:BYTE,AI_WAIT:BYTE,AI_SEED:WORD
    PUBLIC SIGNATURE,OLD_INT9,OLD_INT1C,NEW_INT9,NEW_INT1C,RES_API
    PUBLIC VISIBLE,CUR_SQ,SEL_SQ,HINT_N,HINTS,LAST_FROM,LAST_TO,CHECK_SQ
    PUBLIC GAME_STATE,CONFIRM_NEW,NOTE_TXT,CLOCK,SND_PTR,POP_TICKS
    PUBLIC SANDBOX,SB_START
    PUBLIC BUSY,STACK_TOP,KEY_ACTION,BOARD_HIDE,RESET_GAME,IS_AI_TURN
    PUBLIC SOUND_START,SND_MOVE,SND_BAD,SND_POP

SIGNATURE   DB 'YIJIAN11'           ; found again through the INT 09H vector
OLD_INT9    DD 0
OLD_INT1C   DD 0
VISIBLE     DB 0                    ; 1 = board on screen
BUSY        DB 0                    ; 1 = one of our handlers is at work
POP_TICKS   DB 0                    ; YIJIAN /P: ticks until the menu pops up
HOT_DOWN    DB 0                    ; F12 held: ignore its auto-repeat
ENTER_DOWN  DB 0                    ; Enter/Space held: ignore auto-repeat
HOT_TICKS   DB 0                    ; the two guards clear themselves when
ENTER_TICKS DB 0                    ; no repeat came for GUARD_TICKS ticks
SCAN_CODE   DB 0
CUR_SQ      DB START_CURSOR         ; cursor square
SEL_SQ      DB NO_SQ                ; selected piece
HINT_N      DB 0                    ; legal targets of the selected piece
HINTS       DB 32 DUP(0)
LAST_FROM   DB NO_SQ
LAST_TO     DB NO_SQ
CHECK_SQ    DB NO_SQ                ; king drawn in red (check / mate)
GAME_STATE  DB ST_PLAY
CONFIRM_NEW DB 0                    ; N pressed once, waiting for the second N
SANDBOX     DB 0                    ; 1 = trying out moves in the sandbox
SB_START    DW 0                    ; PLY when the sandbox was opened
SB_CURSOR   DB 0                    ; cursor square at that moment
SB_SIDE     DB 0                    ; side to move in the game: its clock runs
SB_CLOCK    DB 0                    ; 0 = the game was over, no clock runs
API_FAIL    DB 0
DIRTY_N     DB 0
DIRTY       DB 64 DUP(0)            ; squares to redraw
NOTE_TXT    DB 8 DUP(0)             ; Chinese notation of the last move
CLOCK       DW 0,0                  ; timer ticks used by Red, Black
SND_PTR     DW 0                    ; current sound entry, 0 = silent
SND_LEFT    DB 0                    ; ticks left for that entry
SAVE_SS     DW 0
SAVE_SP     DW 0
SAVE_SS1C   DW 0
SAVE_SP1C   DW 0
CURSOR_POS  DW 0                    ; text cursor saved at pop-up
CURSOR_SHAPE DW 0
FEN_BUF     DB 100 DUP(0)
MOVE_BUF    DB 256 DUP(0)

; Sounds: ticks (byte), 8253 divisor (word); ticks 0 ends, divisor 0 rests.
; Divisor = 1193182 / frequency.
SND_MOVE    DB 1
            DW 1491                 ; 800 Hz click
            DB 0
SND_CAPTURE DB 1
            DW 2712                 ; 440 Hz
            DB 2
            DW 1356                 ; 880 Hz
            DB 0
SND_CHECK   DB 2
            DW 1356
            DB 1
            DW 0
            DB 2
            DW 1356
            DB 0
SND_MATE    DB 3
            DW 1522                 ; 784 Hz
            DB 3
            DW 1811                 ; 659 Hz
            DB 3
            DW 2281                 ; 523 Hz
            DB 6
            DW 3044                 ; 392 Hz
            DB 0
SND_BAD     DB 2
            DW 6818                 ; 175 Hz buzz
            DB 0
SND_POP     DB 1
            DW 1140                 ; 1047 Hz
            DB 0

TEXT_SAVE   DB 4000 DUP(0)          ; 80x25 text page under the board
; Work stack of the keyboard, timer and mouse handlers.  BUSY keeps them
; from ever running at the same time, so they can share it.
WORK_STACK  DB 768 DUP(0)
STACK_TOP   LABEL WORD

; ------------------------------------------------------------------
; INT 09H
; ------------------------------------------------------------------

NEW_INT9 PROC FAR
    PUSH AX
    IN AL,60H
    CALL CLAIM_KEY
    JC I9_OWN
    POP AX
    JMP DWORD PTR CS:OLD_INT9       ; not ours: DOS gets the key as usual
I9_OWN:
    MOV CS:SCAN_CODE,AL
    ; The BIOS must read port 60H while it still holds this scan code:
    ; drawing takes milliseconds, and by then the keyboard may already
    ; have delivered the next code.  So acknowledge first, draw after.
    CALL BIOS_DROP
    ; Interrupts stay off in our handlers, but a BIOS or mouse driver call
    ; inside one might switch them on.  Never run the game twice at once.
    CMP CS:BUSY,0
    JE I9_WORK
    POP AX
    IRET
I9_WORK:
    MOV CS:BUSY,1
    MOV CS:SAVE_SS,SS               ; work on the resident stack
    MOV CS:SAVE_SP,SP
    MOV AX,CS
    MOV SS,AX
    MOV SP,OFFSET STACK_TOP
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH DS
    PUSH ES
    MOV DS,AX
    CLD
    MOV AL,SCAN_CODE
    CALL HANDLE_KEY
    POP ES
    POP DS
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    MOV SS,CS:SAVE_SS
    MOV SP,CS:SAVE_SP
    MOV CS:BUSY,0
    POP AX
    IRET
NEW_INT9 ENDP

; AL = scan code -> CF = 1 when the board takes the key: every key while
; the board is shown, and the F12 press at the DOS prompt.
CLAIM_KEY PROC NEAR
    CMP CS:VISIBLE,0
    JNE CK_MINE
    CMP AL,HOTKEY
    JE CK_MINE
    CMP AL,HOTKEY OR 80H
    JNE CK_OTHER
    MOV CS:HOT_DOWN,0               ; F12 released at the prompt
CK_OTHER:
    CLC
    RET
CK_MINE:
    STC
    RET
CLAIM_KEY ENDP

; Let the old handler acknowledge the keyboard and the interrupt
; controller, then forget the character it put in the BIOS buffer.
BIOS_DROP PROC NEAR
    PUSH BX
    PUSH ES
    MOV BX,40H
    MOV ES,BX
    MOV BX,ES:[1CH]                 ; buffer tail before the BIOS runs
    PUSHF
    CALL DWORD PTR CS:OLD_INT9
    MOV ES:[1CH],BX
    POP ES
    POP BX
    RET
BIOS_DROP ENDP

; One key event, AL = scan code (DS = CS).  E0 prefixes are skipped, so
; the grey arrow keys work like the keypad ones.
HANDLE_KEY PROC NEAR
    CMP AL,0E0H
    JE HK_RET
    CMP AL,HOTKEY
    JNE HK_HOT_UP
    MOV HOT_TICKS,GUARD_TICKS       ; a repeat keeps the guard alive
    CMP HOT_DOWN,0
    JNE HK_RET
    MOV HOT_DOWN,1
    MOV POP_TICKS,0                 ; the player was quicker than YIJIAN /P
    CMP VISIBLE,0
    JE HK_SHOW
    JMP BOARD_HIDE
HK_SHOW:
    JMP BOARD_SHOW
HK_HOT_UP:
    CMP AL,HOTKEY OR 80H
    JNE HK_BOARD
    MOV HOT_DOWN,0
    RET
HK_BOARD:
    CMP VISIBLE,0
    JE HK_RET
    MOV AH,AL
    AND AH,7FH
    CMP AH,K_ENTER
    JE HK_ENTER
    CMP AH,K_SPACE
    JNE HK_KEYS
HK_ENTER:
    TEST AL,80H
    JZ HK_ENTER_DOWN
    MOV ENTER_DOWN,0
    RET
HK_ENTER_DOWN:
    MOV ENTER_TICKS,GUARD_TICKS
    CMP ENTER_DOWN,0
    JNE HK_RET                      ; held down: no repeated actions
    MOV ENTER_DOWN,1
HK_KEYS:
    TEST AL,80H
    JNZ HK_RET                      ; other releases mean nothing
    CALL MOUSE_HIDE                 ; the driver's pointer must not be
    CALL CURSOR_HIDE                ; under anything we draw
    CALL KEY_ACTION
    CALL CURSOR_SHOW
    CALL MOUSE_SHOW
HK_RET:
    RET
HANDLE_KEY ENDP

; AL = make code of a key pressed while the board (or a menu) is shown.
KEY_ACTION PROC NEAR
    CMP SCREEN,SCR_GAME
    JE KA_GAME
    JMP MENU_KEY
KA_GAME:
    CMP SANDBOX,0
    JNE KA_NORMAL
    CMP GAME_MODE,MODE_REPLAY
    JNE KA_LIVE
    JMP REPLAY_KEY
KA_LIVE:
    CMP AL,K_S
    JNE KA_NORMAL
    JMP OPEN_BOOK
KA_NORMAL:
    CMP AL,K_N
    JNE KA_NOT_N
    JMP NEW_GAME_KEY
KA_NOT_N:
    CMP CONFIRM_NEW,0               ; any other key cancels "press N again"
    JE KA_DISPATCH
    MOV CONFIRM_NEW,0
    CALL DRAW_STATUS
KA_DISPATCH:
    MOV DX,16
    CMP AL,K_UP
    JE KA_CURSOR
    MOV DX,-16
    CMP AL,K_DOWN
    JE KA_CURSOR
    MOV DX,-1
    CMP AL,K_LEFT
    JE KA_CURSOR
    MOV DX,1
    CMP AL,K_RIGHT
    JE KA_CURSOR
    CMP AL,K_ENTER
    JE KA_ACTION
    CMP AL,K_SPACE
    JE KA_ACTION
    CMP AL,K_ESC
    JE KA_ESC
    CMP AL,K_U
    JE KA_UNDO
    CMP AL,K_BACKSPACE
    JE KA_UNDO
    CMP AL,K_M
    JE KA_MENU
    CMP AL,K_T
    JE KA_SANDBOX
    CMP AL,K_R
    JE KA_RESTART
    RET
KA_MENU:
    CMP GAME_MODE,MODE_REPLAY
    JNE KA_MENU_OK
    RET
KA_MENU_OK:
    JMP OPEN_MENU                   ; the game waits, its clock too
KA_SANDBOX:
    JMP SANDBOX_KEY
KA_RESTART:
    JMP SB_RESTART
KA_CURSOR:
    MOV BL,CUR_SQ
    XOR BH,BH
    ADD BX,DX
    CMP SQFLAGS[BX],0
    JE KA_DONE                      ; stop at the edge of the board
    MOV CUR_SQ,BL
KA_DONE:
    RET
KA_ACTION:
    JMP BOARD_ACTION
KA_ESC:
    JMP DESELECT
KA_UNDO:
    JMP DO_UNDO
KEY_ACTION ENDP

; Enter/Space on the cursor square.
BOARD_ACTION PROC NEAR
    CMP GAME_STATE,ST_MATE
    JAE BA_BAD                      ; game over: only undo or a new game
    CALL IS_AI_TURN
    JC BA_BAD                       ; the computer's pieces are not ours
    CALL PZ_STATE
    CMP AL,2
    JE BA_BAD                       ; endgame failed: undo, retry or menu
    MOV BL,CUR_SQ
    XOR BH,BH
    MOV AL,BOARD[BX]
    OR AL,AL
    JZ BA_TARGET
    MOV AH,AL
    AND AH,BLACK
    CMP AH,SIDE
    JNE BA_TARGET
    CMP BL,SEL_SQ                   ; own piece: select it, or drop the
    JE BA_DESELECT                  ; selection when it is already chosen
    JMP SELECT_PIECE
BA_DESELECT:
    JMP DESELECT
BA_TARGET:
    CMP SEL_SQ,NO_SQ
    JE BA_BAD
    CALL IS_HINT
    JNC BA_BAD
    JMP PLAY_MOVE
BA_BAD:
    MOV SI,OFFSET SND_BAD
    JMP SOUND_START
BOARD_ACTION ENDP

; BL = square of an own piece: select it and mark its legal targets.
SELECT_PIECE PROC NEAR
    CALL DIRTY_SELECTION
    MOV SEL_SQ,BL
    MOV DI,OFFSET MOVE_BUF
    CALL GEN_LEGAL                  ; CX legal moves from BL
    MOV HINT_N,CL
    MOV SI,OFFSET MOVE_BUF+1
    MOV DI,OFFSET HINTS
    JCXZ SP_NONE
SP_COPY:
    MOV AL,[SI]
    MOV [DI],AL
    ADD SI,2
    INC DI
    LOOP SP_COPY
    CALL DIRTY_SELECTION
    JMP FLUSH_DIRTY
SP_NONE:
    CALL DIRTY_SELECTION
    CALL FLUSH_DIRTY
    MOV SI,OFFSET SND_BAD           ; this piece cannot move
    JMP SOUND_START
SELECT_PIECE ENDP

DESELECT PROC NEAR
    CALL DIRTY_SELECTION
    MOV SEL_SQ,NO_SQ
    MOV HINT_N,0
    JMP FLUSH_DIRTY
DESELECT ENDP

; Move the selected piece to BL.
PLAY_MOVE PROC NEAR
    MOV AL,SEL_SQ
    MOV AH,BL
    MOV DI,OFFSET NOTE_TXT
    CALL MOVE_NOTE                  ; notation needs the board before the move
    XOR BH,BH
    MOV DL,BOARD[BX]                ; captured piece, for the sound
    CALL MAKE_MOVE
    JNC PM_DONE_MOVE
    MOV SI,OFFSET SND_BAD           ; history full
    JMP SOUND_START
PM_DONE_MOVE:
    CALL DIRTY_SELECTION
    MOV SEL_SQ,NO_SQ
    MOV HINT_N,0
    MOV BL,LAST_FROM
    CALL ADD_DIRTY
    MOV BL,LAST_TO
    CALL ADD_DIRTY
    MOV LAST_FROM,AL
    MOV LAST_TO,AH
    MOV BL,AL
    CALL ADD_DIRTY
    MOV BL,AH
    CALL ADD_DIRTY
    CALL UPDATE_STATE
    CALL FLUSH_DIRTY
    CALL DRAW_TURN
    CALL DRAW_NOTE
    CALL DRAW_STATUS
    CALL PZ_AFTER                   ; endgame rows and progress
    MOV SI,OFFSET SND_MATE
    CMP GAME_STATE,ST_MATE
    JAE PM_SOUND
    MOV SI,OFFSET SND_CHECK
    CMP GAME_STATE,ST_CHECK
    JE PM_SOUND
    MOV SI,OFFSET SND_MOVE
    OR DL,DL
    JZ PM_SOUND
    MOV SI,OFFSET SND_CAPTURE
PM_SOUND:
    JMP SOUND_START
PLAY_MOVE ENDP

; U / Backspace: take back the last move; in the sandbox only trial moves.
; Against the computer: back to the player's turn, that is the computer's
; reply and the player's move (or only the player's move while the
; computer has not answered yet).
DO_UNDO PROC NEAR
    MOV CX,1                        ; CX = moves to take back
    MOV AX,PLY
    CMP SANDBOX,0
    JE DU_GAME
    SUB AX,SB_START                 ; trial moves on the board
    JMP SHORT DU_FLOOR
DU_GAME:
    CMP GAME_MODE,MODE_AI
    JE DU_PAIR
    CMP GAME_MODE,MODE_PUZZLE
    JNE DU_FLOOR
DU_PAIR:
    MOV DL,SIDE
    CMP DL,AI_SIDE
    JE DU_FLOOR                     ; the computer to move: one is enough
    INC CX
DU_FLOOR:
    CMP AX,CX
    JAE DU_GO
    MOV SI,OFFSET SND_BAD
    JMP SOUND_START
DU_GO:
    CALL DIRTY_SELECTION
    MOV SEL_SQ,NO_SQ
    MOV HINT_N,0
    MOV BL,LAST_FROM
    CALL ADD_DIRTY
    MOV BL,LAST_TO
    CALL ADD_DIRTY
DU_TAKE:
    CALL UNMAKE_MOVE                ; AL = from, AH = to
    MOV BL,AL
    CALL ADD_DIRTY
    MOV BL,AH
    CALL ADD_DIRTY
    LOOP DU_TAKE
    MOV CUR_SQ,AL                   ; cursor back on the piece
    MOV AI_WAIT,AI_DELAY
    CALL REFRESH_LAST
    CALL UPDATE_STATE
    CALL FLUSH_DIRTY
    CALL DRAW_TURN
    CALL DRAW_NOTE
    CALL DRAW_STATUS
    CALL PZ_AFTER
    MOV SI,OFFSET SND_MOVE
    JMP SOUND_START
DO_UNDO ENDP

; LAST_FROM/LAST_TO and NOTE_TXT for the move now at the top of HIST.
REFRESH_LAST PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DI
    MOV LAST_FROM,NO_SQ
    MOV LAST_TO,NO_SQ
    MOV NOTE_TXT,0
    CMP PLY,0
    JE RL_DONE
    CALL UNMAKE_MOVE                ; step back to see the board before it
    MOV DI,OFFSET NOTE_TXT
    CALL MOVE_NOTE
    CALL MAKE_MOVE
    MOV LAST_FROM,AL
    MOV LAST_TO,AH
    MOV BL,AL
    CALL ADD_DIRTY
    MOV BL,AH
    CALL ADD_DIRTY
RL_DONE:
    POP DI
    POP BX
    POP AX
    RET
REFRESH_LAST ENDP

; N: first press asks, the second starts a new game.  Not in the sandbox:
; leave it first.
NEW_GAME_KEY PROC NEAR
    CMP SANDBOX,0
    JE NG_ASK
    MOV SI,OFFSET SND_BAD
    JMP SOUND_START
NG_ASK:
    CMP CONFIRM_NEW,0
    JNE NG_START
    MOV CONFIRM_NEW,1
    JMP DRAW_STATUS
NG_START:
    CALL RESET_GAME
    CALL DRAW_ALL
    MOV SI,OFFSET SND_POP
    JMP SOUND_START
NEW_GAME_KEY ENDP

; Opening position, clocks at zero, nothing selected or marked, no sandbox.
RESET_GAME PROC NEAR
    CMP GAME_MODE,MODE_PUZZLE
    JE RG_LEVEL
    CALL NEW_GAME
    JMP SHORT RG_SET
RG_LEVEL:
    CALL PZ_LOAD                    ; an endgame starts from its own position
RG_SET:
    MOV CLOCK,0
    MOV CLOCK+2,0
    MOV SANDBOX,0
    MOV CUR_SQ,START_CURSOR
    MOV AI_WAIT,AI_DELAY
    CALL RESET_MARKS
    RET
RESET_GAME ENDP

; CF = 1 when the computer is to move in the game on the board: a game
; against it, not over, not in the sandbox, and its side to move.
IS_AI_TURN PROC NEAR
    PUSH AX
    CMP GAME_MODE,MODE_AI
    JE IAT_MODE
    CMP GAME_MODE,MODE_PUZZLE       ; endgame: the computer defends until
    JNE IAT_NO                      ; the level is passed or failed
    CALL PZ_STATE
    OR AL,AL
    JNZ IAT_NO
IAT_MODE:
    CMP SANDBOX,0
    JNE IAT_NO
    CMP GAME_STATE,ST_MATE
    JAE IAT_NO
    MOV AL,SIDE
    CMP AL,AI_SIDE
    JNE IAT_NO
    POP AX
    STC
    RET
IAT_NO:
    POP AX
    CLC
    RET
IS_AI_TURN ENDP

; From the timer: the computer's move, AI_DELAY ticks after its turn came
; with the board and the game on the screen.  The search takes a fraction
; of a second; the keyboard waits meanwhile (see the report).
AI_TICK PROC NEAR
    CMP VISIBLE,0
    JE AIT_RET
    CMP SCREEN,SCR_GAME
    JNE AIT_RESET
    CALL IS_AI_TURN
    JNC AIT_RESET
    CMP AI_WAIT,0
    JE AIT_MOVE
    DEC AI_WAIT
AIT_RET:
    RET
AIT_RESET:
    MOV AI_WAIT,AI_DELAY
    RET
AIT_MOVE:
    MOV AI_WAIT,AI_DELAY
    CALL AI_CHOOSE                  ; AL = from, AH = to
    JC AIT_RET
    CALL MOUSE_HIDE
    CALL CURSOR_HIDE
    CALL DIRTY_SELECTION            ; (nothing is selected on its turn)
    MOV HINT_N,0
    MOV SEL_SQ,AL
    MOV BL,AH
    CALL PLAY_MOVE                  ; as if the player had moved it
    CALL CURSOR_SHOW
    CALL MOUSE_SHOW
    RET
AI_TICK ENDP

; T: into the sandbox from the position on the board, or out of it again.
SANDBOX_KEY PROC NEAR
    CMP SANDBOX,0
    JNE SBK_LEAVE
    CALL IS_AI_TURN                 ; thinking is for the player's turn
    JNC SBK_ENTER
    MOV SI,OFFSET SND_BAD
    JMP SOUND_START
SBK_ENTER:
    MOV SANDBOX,1
    MOV AX,PLY
    MOV SB_START,AX
    MOV AL,CUR_SQ
    MOV SB_CURSOR,AL
    MOV AL,SIDE                     ; thinking time goes on the clock of the
    MOV SB_SIDE,AL                  ; side to move, as long as the game is on
    MOV SB_CLOCK,1
    CMP GAME_STATE,ST_MATE
    JB SBK_CLEAR
    MOV SB_CLOCK,0
SBK_CLEAR:
    MOV SEL_SQ,NO_SQ
    MOV HINT_N,0
    MOV DIRTY_N,0
    JMP SHORT SBK_DRAW
SBK_LEAVE:
    CALL SB_REWIND                  ; the game exactly as it was
    MOV SANDBOX,0
SBK_DRAW:
    CALL DRAW_ALL                   ; other board colours, other panel
    MOV SI,OFFSET SND_POP
    JMP SOUND_START
SANDBOX_KEY ENDP

; R in the sandbox: back to the position it started from.
SB_RESTART PROC NEAR
    CMP SANDBOX,0
    JNE SBR_SANDBOX
    CMP GAME_MODE,MODE_PUZZLE
    JNE SBR_RET                     ; R means nothing in other games
    JMP PZ_RETRY
SBR_SANDBOX:
    MOV AX,PLY
    CMP AX,SB_START
    JE SBR_BAD
    CALL SB_REWIND
    CALL DRAW_ALL
    MOV SI,OFFSET SND_MOVE
    JMP SOUND_START
SBR_BAD:
    MOV SI,OFFSET SND_BAD
    JMP SOUND_START
SBR_RET:
    RET
SB_RESTART ENDP

; Take back every trial move.  Board, side to move, last move and its
; notation, check marks and cursor are the game's again.
SB_REWIND PROC NEAR
SBW_NEXT:
    MOV AX,PLY
    CMP AX,SB_START
    JBE SBW_DONE
    CALL UNMAKE_MOVE
    JMP SBW_NEXT
SBW_DONE:
    CALL RESET_MARKS
    CALL REFRESH_LAST
    MOV DIRTY_N,0
    MOV AL,SB_CURSOR
    MOV CUR_SQ,AL
    RET
SB_REWIND ENDP

RESET_MARKS PROC NEAR
    PUSH AX
    MOV SEL_SQ,NO_SQ
    MOV HINT_N,0
    MOV LAST_FROM,NO_SQ
    MOV LAST_TO,NO_SQ
    MOV CHECK_SQ,NO_SQ
    MOV CONFIRM_NEW,0
    MOV NOTE_TXT,0
    MOV DIRTY_N,0
    CALL GAME_STATUS
    MOV GAME_STATE,AL
    CALL SET_CHECK_SQ
    MOV DIRTY_N,0
    POP AX
    RET
RESET_MARKS ENDP

; GAME_STATE and CHECK_SQ for the side to move; old and new check
; squares are marked for redrawing.
UPDATE_STATE PROC NEAR
    PUSH AX
    PUSH BX
    MOV BL,CHECK_SQ
    CALL ADD_DIRTY
    CALL GAME_STATUS
    MOV GAME_STATE,AL
    CALL SET_CHECK_SQ
    MOV BL,CHECK_SQ
    CALL ADD_DIRTY
    POP BX
    POP AX
    RET
UPDATE_STATE ENDP

SET_CHECK_SQ PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    MOV CHECK_SQ,NO_SQ
    MOV AL,GAME_STATE
    CMP AL,ST_CHECK
    JE SCS_KING
    CMP AL,ST_MATE
    JNE SCS_DONE
SCS_KING:
    MOV BL,SIDE
    XOR BH,BH
    MOV CL,3
    SHR BL,CL
    MOV AL,KING_SQ[BX]
    MOV CHECK_SQ,AL
SCS_DONE:
    POP CX
    POP BX
    POP AX
    RET
SET_CHECK_SQ ENDP

; ------------------------------------------------------------------
; Redraw bookkeeping
; ------------------------------------------------------------------

ADD_DIRTY PROC NEAR                 ; BL = square (NO_SQ is ignored)
    PUSH CX
    PUSH SI
    CMP BL,NO_SQ
    JE AD_DONE
    XOR CH,CH
    MOV CL,DIRTY_N
    MOV SI,OFFSET DIRTY
    JCXZ AD_ADD
AD_SCAN:
    CMP BL,[SI]
    JE AD_DONE
    INC SI
    LOOP AD_SCAN
AD_ADD:
    CMP DIRTY_N,64
    JAE AD_DONE
    MOV [SI],BL
    INC DIRTY_N
AD_DONE:
    POP SI
    POP CX
    RET
ADD_DIRTY ENDP

; The selected square and all its targets.
DIRTY_SELECTION PROC NEAR
    PUSH BX
    PUSH CX
    PUSH SI
    MOV BL,SEL_SQ
    CALL ADD_DIRTY
    XOR CH,CH
    MOV CL,HINT_N
    MOV SI,OFFSET HINTS
    JCXZ DSL_DONE
DSL_NEXT:
    MOV BL,[SI]
    CALL ADD_DIRTY
    INC SI
    LOOP DSL_NEXT
DSL_DONE:
    POP SI
    POP CX
    POP BX
    RET
DIRTY_SELECTION ENDP

FLUSH_DIRTY PROC NEAR
    PUSH BX
    PUSH CX
    PUSH SI
    XOR CH,CH
    MOV CL,DIRTY_N
    MOV SI,OFFSET DIRTY
    JCXZ FD_DONE
FD_NEXT:
    MOV BL,[SI]
    CALL REDRAW_SQ
    INC SI
    LOOP FD_NEXT
FD_DONE:
    MOV DIRTY_N,0
    POP SI
    POP CX
    POP BX
    RET
FLUSH_DIRTY ENDP

; ------------------------------------------------------------------
; Showing and hiding the board
; ------------------------------------------------------------------

; Only from 80x25 colour text mode, page 0; otherwise just a low buzz.
BOARD_SHOW PROC NEAR
    PUSH ES
    MOV AX,40H
    MOV ES,AX
    CMP BYTE PTR ES:[49H],3
    JNE BSH_REFUSE
    CMP WORD PTR ES:[4AH],80
    JNE BSH_REFUSE
    CMP BYTE PTR ES:[62H],0
    JNE BSH_REFUSE
    MOV AL,ES:[84H]                 ; rows - 1 (0 on old BIOSes)
    OR AL,AL
    JZ BSH_ROWS_OK
    CMP AL,24
    JNE BSH_REFUSE
BSH_ROWS_OK:
    MOV AX,ES:[50H]
    MOV CURSOR_POS,AX
    MOV AX,ES:[60H]
    MOV CURSOR_SHAPE,AX
    PUSH DS
    POP ES
    MOV DI,OFFSET TEXT_SAVE
    PUSH DS
    MOV AX,0B800H
    MOV DS,AX
    XOR SI,SI
    MOV CX,2000
    REP MOVSW                       ; keep the text screen
    POP DS
    CALL MOUSE_SAVE                 ; the foreground program's mouse state
IFNDEF NOVIDEO
    MOV AX,0013H
    INT 10H
ENDIF
    MOV VISIBLE,1
    MOV DIRTY_N,0
    CALL POPUP_SCREEN               ; the game, or the menu before the first
    CALL CURSOR_SHOW
    CALL MOUSE_ATTACH               ; our event handler and the pointer
    POP ES
    MOV SI,OFFSET SND_POP
    JMP SOUND_START
BSH_REFUSE:
    POP ES
    MOV SI,OFFSET SND_BAD
    JMP SOUND_START
BOARD_SHOW ENDP

BOARD_HIDE PROC NEAR
    PUSH ES
    CALL SOUND_STOP
    MOV VISIBLE,0
    CALL MOUSE_DETACH               ; pointer off, old event handler back
IFDEF NOVIDEO
    POP ES
    RET
ENDIF
    MOV AX,0003H
    INT 10H
    MOV AX,0B800H
    MOV ES,AX
    XOR DI,DI
    MOV SI,OFFSET TEXT_SAVE
    MOV CX,2000
    REP MOVSW                       ; the text screen comes back
    MOV AH,02H
    XOR BH,BH
    MOV DX,CURSOR_POS
    INT 10H
    MOV AH,01H
    MOV CX,CURSOR_SHAPE
    INT 10H
    CALL MOUSE_RESTORE              ; the whole driver state as it was
    POP ES
    RET
BOARD_HIDE ENDP

; ------------------------------------------------------------------
; Sound and clock
; ------------------------------------------------------------------

SOUND_START PROC NEAR               ; SI -> sound
IFDEF NOSOUND
    RET
ENDIF
    MOV SND_PTR,SI
    CALL SOUND_STEP
    RET
SOUND_START ENDP

; Start the entry at SND_PTR, or go silent at the end.
SOUND_STEP PROC NEAR
    PUSH AX
    PUSH BX
    PUSH SI
    MOV SI,SND_PTR
    OR SI,SI
    JZ SST_OFF
    MOV AL,[SI]
    OR AL,AL
    JZ SST_END
    MOV SND_LEFT,AL
    MOV BX,[SI+1]
    ADD SI,3
    MOV SND_PTR,SI
    OR BX,BX
    JZ SST_OFF
    MOV AL,0B6H                     ; 8253 channel 2, mode 3, low then high byte
    OUT 43H,AL
    MOV AL,BL
    OUT 42H,AL
    MOV AL,BH
    OUT 42H,AL
    IN AL,61H
    OR AL,03H                       ; gate channel 2 to the speaker
    OUT 61H,AL
    JMP SHORT SST_DONE
SST_END:
    MOV SND_PTR,0
    MOV SND_LEFT,0
SST_OFF:
    IN AL,61H
    AND AL,0FCH
    OUT 61H,AL
SST_DONE:
    POP SI
    POP BX
    POP AX
    RET
SOUND_STEP ENDP

SOUND_STOP PROC NEAR
    MOV SND_PTR,0
    MOV SND_LEFT,0
    CALL SOUND_STEP
    RET
SOUND_STOP ENDP

; ------------------------------------------------------------------
; INT 1CH, about 18.2 times a second
; ------------------------------------------------------------------

NEW_INT1C PROC FAR
    ; Key guards: if a key release was lost (for example the DOSBox-X
    ; window lost focus while F12 was down), F12 or Enter would otherwise
    ; stay locked.  Auto-repeat refreshes the count, so a held key still
    ; acts only once.
    CMP CS:HOT_DOWN,0
    JE T_ENTER_GUARD
    DEC CS:HOT_TICKS
    JNZ T_ENTER_GUARD
    MOV CS:HOT_DOWN,0
T_ENTER_GUARD:
    CMP CS:ENTER_DOWN,0
    JE T_WHAT
    DEC CS:ENTER_TICKS
    JNZ T_WHAT
    MOV CS:ENTER_DOWN,0
T_WHAT:
    CMP CS:BUSY,0
    JNE T_CHAIN                     ; skip one tick rather than overlap
    CMP CS:POP_TICKS,0
    JNE T_WORK
    CMP CS:SND_PTR,0
    JNE T_WORK
    CMP CS:VISIBLE,0
    JE T_CHAIN
T_WORK:
    MOV CS:BUSY,1
    PUSH AX
    MOV CS:SAVE_SS1C,SS
    MOV CS:SAVE_SP1C,SP
    MOV AX,CS
    MOV SS,AX
    MOV SP,OFFSET STACK_TOP
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH DS
    PUSH ES
    MOV DS,AX
    CLD
    CALL TIMER_TICK
    POP ES
    POP DS
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    MOV SS,CS:SAVE_SS1C
    MOV SP,CS:SAVE_SP1C
    POP AX
    MOV CS:BUSY,0
T_CHAIN:
    JMP DWORD PTR CS:OLD_INT1C
NEW_INT1C ENDP

; The pop-up asked for by YIJIAN /P, sound timing, the computer's move,
; and the clock of the side to move while the board is up and the game is
; not over.  Hidden board or a menu on the screen = paused clock.
TIMER_TICK PROC NEAR
    CMP POP_TICKS,0
    JE TT_SOUND
    DEC POP_TICKS
    JNZ TT_SOUND
    CMP VISIBLE,0
    JNE TT_SOUND
    JMP BOARD_SHOW                  ; as if F12 had been pressed
TT_SOUND:
    CMP SND_PTR,0
    JE TT_AI
    DEC SND_LEFT
    JNZ TT_AI
    CALL SOUND_STEP
TT_AI:
    CMP GAME_MODE,MODE_REPLAY
    JNE TT_NORMAL
    CALL REPLAY_TICK
    RET
TT_NORMAL:
    CALL AI_TICK                    ; the computer's move when it is due
    CMP GAME_MODE,MODE_PUZZLE
    JNE TT_CLOCK
    RET                             ; endgames have no clock
TT_CLOCK:
IFDEF NOCLOCK
    RET
ENDIF
    CMP VISIBLE,0
    JE TT_DONE
    CMP SCREEN,SCR_GAME
    JNE TT_DONE
    MOV BL,SIDE
    CMP SANDBOX,0
    JE TT_LIVE
    CMP SB_CLOCK,0                  ; sandbox: the player to move in the
    JE TT_DONE                      ; game is thinking, on that side's
    MOV BL,SB_SIDE                  ; clock, whoever moves in the trial
    JMP SHORT TT_COUNT
TT_LIVE:
    CMP GAME_STATE,ST_MATE
    JAE TT_DONE
TT_COUNT:
    XOR BH,BH
    MOV CL,2
    SHR BL,CL                       ; 0 Red, 2 Black: word offset in CLOCK
    CMP CLOCK[BX],0FFFFH
    JE TT_SHOW
    INC CLOCK[BX]
TT_SHOW:
    MOV AL,BL
    SHR AL,1
    CALL DRAW_CLOCK
TT_DONE:
    RET
TIMER_TICK ENDP

; ------------------------------------------------------------------
; Far API
; ------------------------------------------------------------------

; AH = 0  hide the board (used by YIJIAN /U)
; AH = 1  handle scan code AL like the keyboard interrupt (tests)
; AH = 2  write the position as FEN to ES:DI
; AH = 3  load the FEN at ES:DI and play it on the board (tests);
;         CF = 1 if it is not valid
; AH = 4  redraw the screen that is shown, all of it (tests)
; AH = 5  play the position on the board against the computer (tests):
;         AL = level, BL = the computer's side (0 or BLACK), DX = seed
; AH = 7  initialise rules and game (installer, before going resident)
RES_API PROC FAR
    PUSHF
    CLI
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH DS
    PUSH ES
    PUSH CS                         ; not through BX: AH = 5 takes BL
    POP DS
    CLD
    MOV API_FAIL,0
    MOV BUSY,1
    CALL API_DISPATCH
    MOV BUSY,0
    JNC API_OK
    MOV API_FAIL,1
API_OK:
    POP ES
    POP DS
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    POPF                            ; caller's interrupt flag
    PUSH AX
    MOV AL,CS:API_FAIL
    SHR AL,1                        ; CF = failure flag
    POP AX
    RET
RES_API ENDP

API_DISPATCH PROC NEAR
    CMP AH,0
    JE API_HIDE
    CMP AH,1
    JE API_FEED
    CMP AH,2
    JE API_FEN_OUT
    CMP AH,3
    JE API_FEN_IN
    CMP AH,4
    JE API_REDRAW
    CMP AH,5
    JE API_AI
    CMP AH,7
    JE API_INIT
    STC
    RET
API_AI:
    CMP AL,2
    JBE API_LEVEL_OK
    STC
    RET
API_LEVEL_OK:
    MOV AI_LEVEL,AL
    MOV AI_SIDE,BL
    MOV AI_SEED,DX
    MOV AI_WAIT,AI_DELAY
    MOV GAME_MODE,MODE_AI
    MOV GAME_ON,1
    CMP VISIBLE,0
    JE API_DONE
    CMP SCREEN,SCR_GAME
    JNE API_DONE
    CALL MOUSE_HIDE
    CALL CURSOR_HIDE
    CALL DRAW_TURN                  ; "computer thinking" when it is its turn
    CALL CURSOR_SHOW
    CALL MOUSE_SHOW
    JMP SHORT API_DONE
API_HIDE:
    CALL SOUND_STOP
    CMP VISIBLE,0
    JE API_DONE
    CALL BOARD_HIDE
    JMP SHORT API_DONE
API_FEED:
    CALL CLAIM_KEY
    JNC API_DONE
    CALL HANDLE_KEY
    JMP SHORT API_DONE
API_FEN_OUT:
    CALL WRITE_FEN
    JMP SHORT API_DONE
API_FEN_IN:
    JMP LOAD_POSITION
API_REDRAW:
    CMP VISIBLE,0
    JE API_DONE
    CALL MOUSE_HIDE
    CALL CURSOR_HIDE
    CALL REDRAW_SCREEN
    CALL CURSOR_SHOW
    CALL MOUSE_SHOW
    JMP SHORT API_DONE
API_INIT:
    CALL RULE_INIT
    CALL RESET_GAME
    PUSH ES
    MOV AX,40H
    MOV ES,AX
    MOV AX,ES:[6CH]                 ; BIOS tick count: a different game
    POP ES                          ; after every installation
    MOV AI_SEED,AX
API_DONE:
    CLC
    RET
API_DISPATCH ENDP

; Copy the FEN at ES:DI and set it up as a two-player game on the board;
; a bad FEN restores the opening.
LOAD_POSITION PROC NEAR
    MOV GAME_ON,1
    MOV GAME_MODE,MODE_TWO
    MOV SCREEN,SCR_GAME
    MOV SANDBOX,0
    MOV SI,OFFSET FEN_BUF
    MOV CX,99
LP_COPY:
    MOV AL,ES:[DI]
    MOV [SI],AL
    OR AL,AL
    JZ LP_LOAD
    INC DI
    INC SI
    LOOP LP_COPY
    MOV BYTE PTR [SI],0
LP_LOAD:
    MOV SI,OFFSET FEN_BUF
    CALL LOAD_FEN
    PUSHF
    JNC LP_GOOD
    CALL NEW_GAME
LP_GOOD:
    CALL RESET_MARKS
    CMP VISIBLE,0
    JE LP_DONE
    CALL MOUSE_HIDE
    CALL CURSOR_HIDE
    CALL DRAW_ALL
    CALL CURSOR_SHOW
    CALL MOUSE_SHOW
LP_DONE:
    POPF
    RET
LOAD_POSITION ENDP

    INCLUDE YJBOOK.INC
    INCLUDE YJPUZ.INC
RESSEG ENDS
    END
