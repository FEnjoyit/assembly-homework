; YJMENU.ASM - the screens around the game: main menu, mode list, levels
; against the computer and help page.  Each fills the whole mode 13H
; screen and works by keyboard and mouse like the board does.
;
;   main menu   Continue, New game, Help, Hide
;   mode list   Two players, Computer, Replay, Endgames, Back
;   computer    Difficulty, side, Start, Back
;   help page   keys and mouse buttons, Back
;
; The first F12 after installing opens the main menu.  Once a game has
; been started F12 goes straight back to the board, and M (or the panel
; button Menu) opens the menu from the game.  The clock stands still while
; a menu is up.
;
; Every game mode has a fixed number (MODE_ in YJDEFS.INC) and its own
; line in MODE_ITEMS: two players, the computer, saved games (the shelf in
; YJSHELF.INC) and endgame challenges (the list in YJPZLIST.INC).  A line
; whose start routine is 0 would be a reserved mode: drawn dimmed with the
; tag "coming", and choosing it only says so.  A new mode needs its start
; routine in its line, nothing else here.  The sandbox is no mode of its own: it is
; opened from the board (YJKEY.ASM).
    INCLUDE YJDEFS.INC
    INCLUDE YJGLYPH.INC

VGA_SEG     EQU 0A000H
ITEM_SIZE   EQU 16                  ; bytes per item, see MAIN_ITEMS
IT_GAME     EQU 1                   ; item flag: needs a game to go back to
MSG_NONE    EQU 0                   ; footer messages (MENU_MSG)
MSG_CONFIRM EQU 1                   ; "press once more: new game"
MSG_SOON    EQU 2                   ; "<selected mode> coming"
FOOT_Y      EQU 179                 ; footer row of the main menu and mode list

RESSEG SEGMENT PARA PUBLIC 'RES'
    ASSUME CS:RESSEG,DS:RESSEG
    EXTRN VISIBLE:BYTE,PLY:WORD,SIDE:BYTE,GAME_STATE:BYTE,CONFIRM_NEW:BYTE
    EXTRN HOVER_BTN:BYTE,POINT_X:WORD,POINT_Y:WORD,CUR_ON:BYTE
    EXTRN SND_MOVE:BYTE,SND_BAD:BYTE,SND_POP:BYTE
    EXTRN RESET_GAME:NEAR,SOUND_START:NEAR,BOARD_HIDE:NEAR
    EXTRN DRAW_ALL:NEAR,CURSOR_SHOW:NEAR,MOUSE_HIDE:NEAR,MOUSE_SHOW:NEAR
    EXTRN SET_PALETTE:NEAR,CLIP_FULL:NEAR,FILL_RECT:NEAR,HLINE:NEAR
    EXTRN DRAW_TEXT:NEAR,TEXT_WIDTH:NEAR,GLYPH:NEAR,BIG_GLYPH:NEAR
    EXTRN DISC:NEAR,DISC_RIM:BYTE,DISC_FACE:BYTE
    EXTRN SANDBOX:BYTE,SB_START:WORD
    EXTRN AI_LEVEL:BYTE,AI_SIDE:BYTE
    PUBLIC SCREEN,GAME_ON,GAME_MODE,LIST_SEL,MENU_MSG,MENU_CONFIRM
    PUBLIC POPUP_SCREEN,OPEN_MENU,REDRAW_SCREEN,MENU_KEY,MENU_MOUSE

SCREEN      DB SCR_GAME             ; what is shown while VISIBLE
GAME_ON     DB 0                    ; 1 once a game was started in the menu
GAME_MODE   DB MODE_TWO             ; the mode of that game
LIST_SEL    DB 1                    ; selected item of the list screen
MENU_MSG    DB MSG_NONE             ; footer message
MENU_CONFIRM DB 0                   ; Two players chosen once during a game
MAIN_SEL    DB 1                    ; main menu item to come back to
FOOT_BUF    DB 40 DUP(0)            ; footer text put together

T_SUBTITLE  DB GLYPH_TAG+G_ZHU,GLYPH_TAG+G_LIU,GLYPH_TAG+G_SHI,GLYPH_TAG+G_ZHONG
            DB GLYPH_TAG+G_GUO,GLYPH_TAG+G_XIANG_B,GLYPH_TAG+G_QI,0
T_CONTINUE  DB GLYPH_TAG+G_JI_C,GLYPH_TAG+G_XU,GLYPH_TAG+G_DUI,GLYPH_TAG+G_JU,0
T_NEWGAME   DB GLYPH_TAG+G_XIN,GLYPH_TAG+G_DE,GLYPH_TAG+G_DUI,GLYPH_TAG+G_JU,0
T_HELP      DB GLYPH_TAG+G_CAO,GLYPH_TAG+G_ZUO_W,GLYPH_TAG+G_SHUO,GLYPH_TAG+G_MING,0
T_HIDE      DB GLYPH_TAG+G_SHOU,GLYPH_TAG+G_QI2,0
T_MODES     DB GLYPH_TAG+G_XUAN,GLYPH_TAG+G_ZE,GLYPH_TAG+G_MO,GLYPH_TAG+G_SHI,0
T_TWO       DB GLYPH_TAG+G_SHUANG,GLYPH_TAG+G_REN,GLYPH_TAG+G_DUI,GLYPH_TAG+G_YI,0
T_AI        DB GLYPH_TAG+G_REN,GLYPH_TAG+G_JI_M,GLYPH_TAG+G_DUI,GLYPH_TAG+G_YI,0
T_REPLAY    DB GLYPH_TAG+G_QI,GLYPH_TAG+G_PU,GLYPH_TAG+G_FU,GLYPH_TAG+G_PAN,0
T_PUZZLE    DB GLYPH_TAG+G_CAN,GLYPH_TAG+G_JU,GLYPH_TAG+G_CHUANG,GLYPH_TAG+G_GUAN,0
T_SANDBOX   DB GLYPH_TAG+G_TUI_P,GLYPH_TAG+G_YAN,GLYPH_TAG+G_SHA_S,GLYPH_TAG+G_PAN,0
T_BACK      DB GLYPH_TAG+G_FAN,GLYPH_TAG+G_HUI_B,0
T_SOON      DB GLYPH_TAG+G_DAI,GLYPH_TAG+G_KAI,GLYPH_TAG+G_FANG_F,0
 ; Settings use item numbers, separate from the live game until Start.
PICK_LEVEL  DB 2
PICK_SIDE   DB 4
T_DIFFICULT DB GLYPH_TAG+G_NAN,GLYPH_TAG+G_DU,0
T_COLOUR    DB GLYPH_TAG+G_ZHI,GLYPH_TAG+G_ZI,0
T_AS_RED    DB GLYPH_TAG+G_HONG,GLYPH_TAG+G_FANG,' ',GLYPH_TAG+G_XIAN,GLYPH_TAG+G_ZOU,0
T_AS_BLACK  DB GLYPH_TAG+G_HEI,GLYPH_TAG+G_FANG,' ',GLYPH_TAG+G_HOU,GLYPH_TAG+G_ZOU,0
T_START     DB GLYPH_TAG+G_KAI,GLYPH_TAG+G_SHI,GLYPH_TAG+G_DUI,GLYPH_TAG+G_YI,0
T_AIHINT    DB 18H,19H,' ',GLYPH_TAG+G_XUAN,GLYPH_TAG+G_ZE,'   ',1BH,1AH,' ',GLYPH_TAG+G_YI_M,GLYPH_TAG+G_DONG,'   Enter ',GLYPH_TAG+G_KAI,GLYPH_TAG+G_JU,0
T_LEVEL     DW T_BEGINNER,T_INTERMED,T_ADVANCED
T_ADVANCED  DB ' ',GLYPH_TAG+G_GAO,GLYPH_TAG+G_JI_J,0
T_BEGINNER  DB ' ',GLYPH_TAG+G_CHU_B,GLYPH_TAG+G_JI_J,0
T_INTERMED  DB ' ',GLYPH_TAG+G_ZHONG,GLYPH_TAG+G_JI_J,0
T_ESC       DB 'Esc',0
T_F12       DB 'F12',0
T_ARROW     DB 10H,0
T_SPACE     DB ' ',0
T_HINT      DB 18H,19H,' ',GLYPH_TAG+G_XUAN,GLYPH_TAG+G_ZE,'    Enter '
            DB GLYPH_TAG+G_QUE,GLYPH_TAG+G_DING,0
T_CONFIRM   DB GLYPH_TAG+G_ZAI,GLYPH_TAG+G_AN,GLYPH_TAG+G_N1,GLYPH_TAG+G_CI
            DB GLYPH_TAG+G_XIN,GLYPH_TAG+G_JU,0     ; press once more: new game
T_MOVED     DB '  ',GLYPH_TAG+G_YI_D,GLYPH_TAG+G_ZOU,' ',0
T_TRIED     DB '  ',GLYPH_TAG+G_SHI_T,GLYPH_TAG+G_ZOU,' ',0
T_STEPS     DB ' ',GLYPH_TAG+G_BU,'  ',0
T_RTURN     DB GLYPH_TAG+G_HONG,GLYPH_TAG+G_FANG,GLYPH_TAG+G_ZOU,GLYPH_TAG+G_QI,0
T_BTURN     DB GLYPH_TAG+G_HEI,GLYPH_TAG+G_FANG,GLYPH_TAG+G_ZOU,GLYPH_TAG+G_QI,0
T_RWIN      DB GLYPH_TAG+G_HONG,GLYPH_TAG+G_FANG,GLYPH_TAG+G_SHENG,0
T_BWIN      DB GLYPH_TAG+G_HEI,GLYPH_TAG+G_FANG,GLYPH_TAG+G_SHENG,0
; help page
T_KEYBOARD  DB GLYPH_TAG+G_JIAN_K,GLYPH_TAG+G_PAN,0
T_MOUSE     DB GLYPH_TAG+G_SHU,GLYPH_TAG+G_BIAO,0
T_MENU      DB GLYPH_TAG+G_CAI,GLYPH_TAG+G_DAN,0
T_ARROWS    DB 18H,19H,1BH,1AH,0
T_ENTER     DB 'Enter',0
T_KEY_U     DB 'U',0
T_KEY_N     DB 'N',0
T_KEY_M     DB 'M',0
T_KEY_T     DB 'T',0
T_KEY_R     DB 'R',0
T_IN_OUT    DB GLYPH_TAG+G_JIN,GLYPH_TAG+G_CHU_O,GLYPH_TAG+G_TUI_P,GLYPH_TAG+G_YAN,0
T_TO_START  DB GLYPH_TAG+G_HUI_B,GLYPH_TAG+G_DAO,GLYPH_TAG+G_QI2,GLYPH_TAG+G_DIAN,0
T_MOVE_CUR  DB GLYPH_TAG+G_YI_M,GLYPH_TAG+G_DONG,GLYPH_TAG+G_GUANG,GLYPH_TAG+G_BIAO,0
T_PICK      DB GLYPH_TAG+G_XUAN,GLYPH_TAG+G_ZI,GLYPH_TAG+G_LUO,GLYPH_TAG+G_ZI,0
T_CANCEL    DB GLYPH_TAG+G_QU,GLYPH_TAG+G_XIAO,GLYPH_TAG+G_XUAN,GLYPH_TAG+G_ZHONG,0
T_UNDO      DB GLYPH_TAG+G_HUI,GLYPH_TAG+G_QI,0
T_NEW_TWICE DB GLYPH_TAG+G_XIN,GLYPH_TAG+G_JU,'(',GLYPH_TAG+G_LIANG,GLYPH_TAG+G_CI,')',0
T_LEFT_BTN  DB GLYPH_TAG+G_ZUO_L,GLYPH_TAG+G_JIAN_K,0
T_RIGHT_BTN DB GLYPH_TAG+G_YOU,GLYPH_TAG+G_JIAN_K,0

; Items, numbered from 1 in the order listed: x0, y0, x1, y1, label,
; text on the right (0 = none), routine (0 = reserved mode), flags.
MAIN_ITEMS  DW 90,88,229,105,   T_CONTINUE,T_ESC,ACT_RESUME,IT_GAME
            DW 90,110,229,127,  T_NEWGAME,0,ACT_MODES,0
            DW 90,132,229,149,  T_HELP,0,ACT_HELP,0
            DW 90,154,229,171,  T_HIDE,T_F12,BOARD_HIDE,0
; One line per game mode, in MODE_ order, then Back.
MODE_ITEMS  DW 90,52,229,69,    T_TWO,0,START_TWO,0         ; MODE_TWO
            DW 90,74,229,91,    T_AI,0,ACT_AI,0             ; MODE_AI
            DW 90,96,229,113,   T_REPLAY,0,OPEN_BOOK,0         ; MODE_REPLAY
            DW 90,118,229,135,  T_PUZZLE,0,OPEN_PUZZLES,0   ; MODE_PUZZLE
            DW 90,140,229,157,  T_BACK,T_ESC,ACT_MAIN,0
HELP_ITEMS  DW 112,176,207,193, T_BACK,T_ESC,ACT_MAIN,0
AI_ITEMS    DW 82,49,145,70,    T_BEGINNER+1,0,AI_PICK,0
            DW 151,49,214,70,   T_INTERMED+1,0,AI_PICK,0
            DW 220,49,283,70,   T_ADVANCED+1,0,AI_PICK,0
            DW 82,86,179,107,   T_AS_RED,0,AI_PICK,0
            DW 186,86,283,107,  T_AS_BLACK,0,AI_PICK,0
            DW 36,134,178,155,  T_START,T_ENTER,START_AI,0
            DW 186,134,283,155, T_BACK,T_ESC,ACT_TO_MODES,0

; Per list screen, SCR_MENU first: items, number of items, the routine
; that draws the rest of the screen, what Esc and the right button do.
LISTS       DW MAIN_ITEMS,4,DRAW_MAIN_BG,ACT_RESUME
            DW MODE_ITEMS,MODE_COUNT+1,DRAW_MODES_BG,ACT_MAIN
            DW HELP_ITEMS,1,DRAW_HELP_BG,ACT_MAIN
            DW AI_ITEMS,7,DRAW_AI_BG,ACT_TO_MODES
            DW BOOK_ITEMS,4,BOOK_BG,BOOK_BACK
            DW SLOT_ITEMS,4,SLOT_BG,OPEN_BOOK
            DW PZ_ITEMS,PZ_LINES+1,DRAW_PZ_BG,ACT_PZ_BACK

; Help page text: x, y, colour, string; 0 ends.
HELP_TEXT   DW 28,36,C_RTEXT,T_KEYBOARD,    184,36,C_RTEXT,T_MOUSE
            DW 28,56,C_GOLD,T_ARROWS,       76,56,C_TEXT,T_MOVE_CUR
            DW 28,73,C_GOLD,T_ENTER,        76,73,C_TEXT,T_PICK
            DW 28,90,C_GOLD,T_ESC,          76,90,C_TEXT,T_CANCEL
            DW 28,107,C_GOLD,T_KEY_U,       76,107,C_TEXT,T_UNDO
            DW 28,124,C_GOLD,T_KEY_N,       76,124,C_TEXT,T_NEW_TWICE
            DW 28,141,C_GOLD,T_KEY_M,       76,141,C_TEXT,T_MENU
            DW 28,158,C_GOLD,T_F12,         76,158,C_TEXT,T_HIDE
            DW 184,56,C_GOLD,T_LEFT_BTN,    232,56,C_TEXT,T_PICK
            DW 184,73,C_GOLD,T_RIGHT_BTN,   232,73,C_TEXT,T_CANCEL
            DW 184,107,C_RTEXT,T_SANDBOX
            DW 184,124,C_GOLD,T_KEY_T,      232,124,C_TEXT,T_IN_OUT
            DW 184,141,C_GOLD,T_KEY_R,      232,141,C_TEXT,T_TO_START
            DW 184,158,C_GOLD,T_KEY_U,      232,158,C_TEXT,T_UNDO
            DW 0

; Frame of the menu screens: thin rectangle, gold corners (x0,y0,x1,y1)
FRAME_LINES DW 3,3,316,3, 3,196,316,196, 3,4,3,195, 316,4,316,195
FRAME_GOLD  DW 1,1,12,2, 1,3,2,12, 307,1,318,2, 317,3,318,12
            DW 1,197,12,198, 1,187,2,196, 307,197,318,198, 317,187,318,196

; ------------------------------------------------------------------
; Entry points (DS = CS)
; ------------------------------------------------------------------

; The board just came up: the game when one was started, else the menu.
POPUP_SCREEN PROC NEAR
    CMP GAME_ON,0
    JE OPEN_MENU
    MOV SCREEN,SCR_GAME
    JMP DRAW_ALL
POPUP_SCREEN ENDP

; Main menu: at the first pop-up, or from the game (M, button Menu).
OPEN_MENU PROC NEAR
    MOV SCREEN,SCR_MENU
    MOV HOVER_BTN,0                 ; the panel buttons are gone
    MOV CONFIRM_NEW,0
    MOV AL,1                        ; Continue when there is a game,
    CMP GAME_ON,0
    JNE OM_SEL
    MOV AL,2                        ; else New game
OM_SEL:
    MOV MAIN_SEL,AL
    JMP ACT_MAIN
OPEN_MENU ENDP

; Far API AH = 4: the screen that is shown, all of it.
REDRAW_SCREEN PROC NEAR
    CMP SCREEN,SCR_GAME
    JE RS_GAME
    JMP DRAW_LIST
RS_GAME:
    JMP DRAW_ALL
REDRAW_SCREEN ENDP

; AL = make code of a key pressed on a list screen.  Up and down move
; round the list, Enter and Space run the item, Esc goes back.  On the
; help page every key goes back.
MENU_KEY PROC NEAR
    CMP SCREEN,SCR_SLOT
    JNE MK_READ_BOOK
    MOV BL,2
    CMP AL,K_S
    JE MK_DIRECT
    INC BL
    CMP AL,K_D
    JNE MK_NOT_BOOK
MK_DIRECT:
    MOV AL,BL
    CALL SELECT_ITEM
    JMP RUN_ITEM
MK_READ_BOOK:
    CMP SCREEN,SCR_BOOK
    JNE MK_NOT_BOOK
    CMP AL,K_S
    JE MK_SAVE
    CMP AL,K_D
    JNE MK_NOT_BOOK
    MOV AH,3
    JMP SHORT MK_SHORTCUT
MK_SAVE:
    MOV AH,2
MK_SHORTCUT:
    CMP LIST_SEL,3
    JA MK_NOT_BOOK
    MOV AL,LIST_SEL
    MOV BOOK_ID,AL
    MOV SCREEN,SCR_SLOT
    MOV AL,AH
    CALL SHOW_LIST
    MOV AL,LIST_SEL
    JMP RUN_ITEM
MK_NOT_BOOK:
    CMP SCREEN,SCR_AI
    JNE MK_LIST
    JMP AI_KEY
MK_LIST:
    CMP SCREEN,SCR_HELP
    JE MK_ESC
    CALL LIST_INFO
    MOV CL,[SI+2]                   ; number of items
    MOV BL,LIST_SEL
    CMP AL,K_UP
    JE MK_UP
    CMP AL,K_DOWN
    JE MK_DOWN
    CMP AL,K_ENTER
    JE MK_RUN
    CMP AL,K_SPACE
    JE MK_RUN
    CMP AL,K_ESC
    JE MK_ESC
    RET
MK_UP:
    DEC BL
    JNZ MK_MOVE
    MOV BL,CL                       ; from the first to the last
    JMP SHORT MK_MOVE
MK_DOWN:
    INC BL
    CMP BL,CL
    JBE MK_MOVE
    MOV BL,1
MK_MOVE:
    MOV AL,BL
    CALL SELECT_ITEM
    MOV SI,OFFSET SND_MOVE
    JMP SOUND_START
MK_RUN:
    MOV AL,BL
    JMP RUN_ITEM
MK_ESC:
    CALL LIST_INFO
    JMP WORD PTR [SI+6]
MENU_KEY ENDP

; Mouse event on a list screen: BP = event bits, POINT_X/POINT_Y set.
; The pointer selects the item it is on, the left button runs it (on the
; help page a click anywhere goes back), the right button is Esc.
MENU_MOUSE PROC NEAR
    CALL ITEM_AT                    ; AL = item under the pointer, 0 = none
    TEST BP,EV_LEFT OR EV_RIGHT
    JNZ MM_DRAW
    OR AL,AL
    JZ MM_RET
    CMP AL,LIST_SEL
    JE MM_RET
MM_DRAW:
    CALL MOUSE_HIDE
    OR AL,AL
    JZ MM_LEFT
    CALL SELECT_ITEM
MM_LEFT:
    TEST BP,EV_LEFT
    JZ MM_RIGHT
    CMP SCREEN,SCR_HELP
    JE MM_ESC
    OR AL,AL
    JZ MM_SHOW
    CALL RUN_ITEM
    JMP SHORT MM_SHOW
MM_RIGHT:
    TEST BP,EV_RIGHT
    JZ MM_SHOW
MM_ESC:
    CALL LIST_INFO
    CALL WORD PTR [SI+6]
MM_SHOW:
    CALL CURSOR_SHOW                ; back on the board: its cursor
    CALL MOUSE_SHOW                 ; (both do nothing once it is hidden)
MM_RET:
    RET
MENU_MOUSE ENDP

; ------------------------------------------------------------------
; Items
; ------------------------------------------------------------------

; SI -> LISTS line of the list screen in SCREEN.
LIST_INFO PROC NEAR
    PUSH AX
    MOV AL,SCREEN
    XOR AH,AH
    DEC AX
    SHL AX,1
    SHL AX,1
    SHL AX,1                        ; 8 bytes per line
    ADD AX,OFFSET LISTS
    MOV SI,AX
    POP AX
    RET
LIST_INFO ENDP

; AL = item number -> DI -> its line in the item table.
ITEM_PTR PROC NEAR
    PUSH AX
    PUSH CX
    PUSH SI
    CALL LIST_INFO
    XOR AH,AH
    DEC AX
    MOV CL,4
    SHL AX,CL                       ; ITEM_SIZE bytes per item
    ADD AX,[SI]
    MOV DI,AX
    POP SI
    POP CX
    POP AX
    RET
ITEM_PTR ENDP

; DI -> item: CF = 1 when it can be used now (not a reserved mode, and
; Continue only with a game to go back to).
ITEM_ON PROC NEAR
    CMP WORD PTR [DI+12],0
    JE ION_OFF
    TEST WORD PTR [DI+14],IT_GAME
    JZ ION_ON
    CMP GAME_ON,0
    JE ION_OFF
ION_ON:
    STC
    RET
ION_OFF:
    CLC
    RET
ITEM_ON ENDP

; POINT_X, POINT_Y -> AL = item under the pointer, 0 = none.
ITEM_AT PROC NEAR
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    CALL LIST_INFO
    MOV DI,[SI]
    MOV CL,[SI+2]
    MOV AL,1
IA_ITEM:
    MOV DX,POINT_X
    CMP DX,[DI]
    JB IA_NEXT
    CMP DX,[DI+4]
    JA IA_NEXT
    MOV DX,POINT_Y
    CMP DX,[DI+2]
    JB IA_NEXT
    CMP DX,[DI+6]
    JBE IA_DONE
IA_NEXT:
    ADD DI,ITEM_SIZE
    INC AL
    CMP AL,CL
    JBE IA_ITEM
    XOR AL,AL
IA_DONE:
    POP DI
    POP SI
    POP DX
    POP CX
    RET
ITEM_AT ENDP

; AL = item to select.  The old and the new one are redrawn; a message in
; the footer (and a pending confirmation) goes away.
SELECT_ITEM PROC NEAR
    CMP AL,LIST_SEL
    JE SEL_DONE
    PUSH AX
    MOV AH,LIST_SEL
    MOV LIST_SEL,AL
    MOV AL,AH
    CALL DRAW_ITEM
    POP AX
    CALL DRAW_ITEM
    MOV MENU_CONFIRM,0
    CMP MENU_MSG,MSG_NONE
    JE SEL_DONE
    MOV MENU_MSG,MSG_NONE
    CALL DRAW_FOOTER
SEL_DONE:
    RET
SELECT_ITEM ENDP

; AL = item: run its routine.  A reserved mode only puts "<mode> coming"
; in the footer; an item that cannot be used now just buzzes.
RUN_ITEM PROC NEAR
    CALL ITEM_PTR
    MOV BX,[DI+12]
    OR BX,BX
    JZ RI_SOON
    CALL ITEM_ON
    JNC RI_BAD
    JMP BX
RI_SOON:
    MOV MENU_MSG,MSG_SOON
    MOV MENU_CONFIRM,0
    CALL DRAW_FOOTER
RI_BAD:
    JMP BAD_SOUND
RUN_ITEM ENDP

; ------------------------------------------------------------------
; Item routines
; ------------------------------------------------------------------

; Continue, and Esc in the main menu.  The caller puts the cursor back.
ACT_RESUME PROC NEAR
    CMP GAME_ON,0
    JE AR_BAD
    MOV SCREEN,SCR_GAME
    JMP DRAW_ALL
AR_BAD:
    JMP BAD_SOUND
ACT_RESUME ENDP

ACT_MODES PROC NEAR                 ; New game: the list of modes
    MOV AL,LIST_SEL
    MOV MAIN_SEL,AL
    MOV SCREEN,SCR_MODES
    MOV AL,MODE_TWO+1
    JMP SHOW_LIST
ACT_MODES ENDP

ACT_HELP PROC NEAR                  ; Help
    MOV AL,LIST_SEL
    MOV MAIN_SEL,AL
    MOV SCREEN,SCR_HELP
    MOV AL,1
    JMP SHOW_LIST
ACT_HELP ENDP

ACT_MAIN PROC NEAR                  ; Back: the main menu, same item as before
    MOV SCREEN,SCR_MENU
    MOV AL,MAIN_SEL
    JMP SHOW_LIST
ACT_MAIN ENDP

; AL = item to select; the list screen in SCREEN is drawn afresh.
SHOW_LIST PROC NEAR
    MOV LIST_SEL,AL
    MOV MENU_MSG,MSG_NONE
    MOV MENU_CONFIRM,0
    JMP DRAW_LIST
SHOW_LIST ENDP

ACT_AI PROC NEAR                    ; Computer: levels and sides
    MOV SCREEN,SCR_AI
    MOV AL,PICK_LEVEL
    JMP SHOW_LIST
ACT_AI ENDP

ACT_TO_MODES PROC NEAR              ; Back from there: the mode list
    MOV SCREEN,SCR_MODES
    MOV AL,MODE_AI+1
    JMP SHOW_LIST
ACT_TO_MODES ENDP

; Two players.  During an unfinished game the first choice only asks.
START_TWO PROC NEAR
    CALL ASK_FIRST
    JC STW_RET
    MOV AL,MODE_TWO
    JMP BEGIN_GAME
STW_RET:
    RET
START_TWO ENDP

 ; Arrow keys change a choice immediately. Hover alone only moves focus.
AI_KEY PROC NEAR
    MOV BL,LIST_SEL
    CMP AL,K_ESC
    JNE AK_TEST
    JMP ACT_TO_MODES
AK_TEST:
    CMP AL,K_ENTER
    JE AK_GO
    CMP AL,K_SPACE
    JE AK_GO
    CMP AL,K_UP
    JE AK_UP
    CMP AL,K_DOWN
    JE AK_DOWN
    CMP AL,K_LEFT
    JE AK_LEFT
    CMP AL,K_RIGHT
    JNE AK_RET
    MOV AL,BL
    XOR AH,AH
    MOV SI,AX
    MOV AL,NEXT_OPTION[SI-1]
    JMP SHORT AK_CHOOSE
AK_LEFT:
    MOV AL,BL
    XOR AH,AH
    MOV SI,AX
    MOV AL,PREV_OPTION[SI-1]
AK_CHOOSE:
    CALL SELECT_ITEM
    CMP AL,5
    JA AK_RET
    JMP AI_PICK
AK_GO:
    CMP BL,7
    JNE AK_START
    JMP ACT_TO_MODES
AK_START:
    JMP START_AI
AK_UP:
    MOV AL,7
    CMP BL,3
    JBE AK_FOCUS
    MOV AL,PICK_LEVEL
    CMP BL,5
    JBE AK_FOCUS
    MOV AL,PICK_SIDE
    JMP SHORT AK_FOCUS
AK_DOWN:
    MOV AL,PICK_SIDE
    CMP BL,3
    JBE AK_FOCUS
    MOV AL,6
    CMP BL,5
    JBE AK_FOCUS
    MOV AL,PICK_LEVEL
AK_FOCUS:
    JMP SELECT_ITEM
AK_RET:
    RET
AI_KEY ENDP
NEXT_OPTION DB 2,3,1,5,4,7,6
PREV_OPTION DB 3,1,2,5,4,7,6

AI_PICK PROC NEAR
    CMP AL,3
    JA AP_SIDE
    XCHG AL,PICK_LEVEL
    JMP SHORT AP_PAINT
AP_SIDE:
    XCHG AL,PICK_SIDE
AP_PAINT:
    CALL DRAW_ITEM
    MOV AL,LIST_SEL
    CALL DRAW_ITEM
    RET
AI_PICK ENDP

START_AI PROC NEAR
    CALL ASK_FIRST
    JC SAI_RET
    MOV AL,PICK_LEVEL
    DEC AL
    MOV AI_LEVEL,AL
    MOV AI_SIDE,BLACK
    CMP PICK_SIDE,4
    JE SAI_SIDE
    MOV AI_SIDE,0
SAI_SIDE:
    MOV AL,MODE_AI
    JMP BEGIN_GAME
SAI_RET:
    RET
START_AI ENDP

; CF = 1 when a new game would end an unfinished one and this is the
; first time it was chosen: the footer asks for a second choice.
ASK_FIRST PROC NEAR
    CMP MENU_CONFIRM,0
    JNE AF_GO
    CMP GAME_ON,0
    JE AF_GO
    CMP PLY,0
    JE AF_GO
    CMP GAME_STATE,ST_MATE
    JAE AF_GO
    MOV MENU_CONFIRM,1
    MOV MENU_MSG,MSG_CONFIRM
    CALL DRAW_FOOTER
    STC
    RET
AF_GO:
    CLC
    RET
ASK_FIRST ENDP

; AL = mode: a new game in that mode, on the board.
BEGIN_GAME PROC NEAR
    MOV GAME_MODE,AL
    MOV GAME_ON,1
    MOV SCREEN,SCR_GAME
    MOV MENU_CONFIRM,0
    MOV MENU_MSG,MSG_NONE
    CALL RESET_GAME
    CALL DRAW_ALL
    MOV SI,OFFSET SND_POP
    JMP SOUND_START
BEGIN_GAME ENDP

BAD_SOUND PROC NEAR
    MOV SI,OFFSET SND_BAD
    JMP SOUND_START
BAD_SOUND ENDP

; ------------------------------------------------------------------
; Drawing.  Each routine sets ES to video memory itself.
; ------------------------------------------------------------------

; The list screen in SCREEN, all of it.
DRAW_LIST PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    CALL SET_PALETTE
    CALL CLIP_FULL
    MOV CUR_ON,0                    ; the board cursor went with the board
    XOR AX,AX
    XOR DX,DX
    MOV BX,319
    MOV SI,199
    MOV CL,C_PANEL
    CALL FILL_RECT
    MOV CL,C_DIM
    MOV DI,OFFSET FRAME_LINES
    MOV BP,4
    CALL RECTS
    MOV CL,C_GOLD
    MOV DI,OFFSET FRAME_GOLD
    MOV BP,8
    CALL RECTS
    CALL LIST_INFO
    CALL WORD PTR [SI+4]            ; title and text of this screen
    CALL LIST_INFO
    MOV AL,1
DL_ITEM:
    CALL DRAW_ITEM
    INC AL
    CMP AL,[SI+2]
    JBE DL_ITEM
    CALL DRAW_FOOTER
    POP ES
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_LIST ENDP

; DI -> BP rectangles (x0, y0, x1, y1), filled with colour CL.
RECTS PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH SI
RC_NEXT:
    MOV AX,[DI]
    MOV DX,[DI+2]
    MOV BX,[DI+4]
    MOV SI,[DI+6]
    CALL FILL_RECT
    ADD DI,8
    DEC BP
    JNZ RC_NEXT
    POP SI
    POP DX
    POP BX
    POP AX
    RET
RECTS ENDP

; Main menu: the title YI JIAN three times enlarged over a shadow, the
; subtitle between a red and a black general, a line.
DRAW_MAIN_BG PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    MOV CH,3
    MOV CL,C_EDGE
    MOV DX,10
    MOV AX,106
    MOV BL,G_YI
    CALL BIG_GLYPH
    MOV AX,170
    MOV BL,G_JIAN
    CALL BIG_GLYPH
    MOV CL,C_GOLD
    MOV DX,8
    MOV AX,104
    MOV BL,G_YI
    CALL BIG_GLYPH
    MOV AX,168
    MOV BL,G_JIAN
    CALL BIG_GLYPH
    MOV DX,62
    MOV CL,C_TEXT
    MOV SI,OFFSET T_SUBTITLE
    CALL CENTRE_X
    MOV AX,84
    MOV BL,G_SHUAI
    MOV CL,C_RED
    CALL TITLE_PIECE
    MOV AX,236
    MOV BL,G_JIANG
    MOV CL,C_INK
    CALL TITLE_PIECE
    MOV AX,40
    MOV BX,279
    MOV DX,82
    MOV CL,C_DIM
    CALL HLINE
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_MAIN_BG ENDP

; A piece beside the subtitle: AX = centre x, BL = glyph, CL = ink.
TITLE_PIECE PROC NEAR
    PUSH CX
    PUSH DX
    PUSH SI
    MOV DX,70
    PUSH CX
    MOV CL,C_EDGE
    MOV SI,OFFSET DISC_RIM
    CALL DISC
    MOV CL,C_FACE
    MOV SI,OFFSET DISC_FACE
    CALL DISC
    POP CX
    PUSH AX
    SUB AX,8
    SUB DX,8
    CALL GLYPH
    POP AX
    POP SI
    POP DX
    POP CX
    RET
TITLE_PIECE ENDP

DRAW_MODES_BG PROC NEAR             ; "choose a mode" and a line
    PUSH SI
    MOV SI,OFFSET T_MODES
    CALL LIST_TITLE
    POP SI
    RET
DRAW_MODES_BG ENDP

DRAW_AI_BG PROC NEAR                ; "against the computer" and a line
    PUSH SI
    MOV SI,OFFSET T_AI
    CALL LIST_TITLE
    MOV AX,36
    MOV DX,52
    MOV CL,C_TEXT
    MOV SI,OFFSET T_DIFFICULT
    CALL DRAW_TEXT
    MOV AX,36
    MOV DX,89
    MOV SI,OFFSET T_COLOUR
    CALL DRAW_TEXT
    MOV AX,36
    MOV BX,283
    MOV DX,120
    MOV CL,C_DIM
    CALL HLINE
    POP SI
    RET
DRAW_AI_BG ENDP

; SI -> title of a list screen: centred in gold, a line below it.
LIST_TITLE PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    MOV DX,10
    MOV CL,C_GOLD
    CALL CENTRE_X
    MOV AX,40
    MOV BX,279
    MOV DX,30
    MOV CL,C_DIM
    CALL HLINE
    POP DX
    POP CX
    POP BX
    POP AX
    RET
LIST_TITLE ENDP

; Help: keyboard on the left, mouse and menu keys on the right.
DRAW_HELP_BG PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV DX,8
    MOV CL,C_GOLD
    MOV SI,OFFSET T_HELP
    CALL CENTRE_X
    MOV CL,C_DIM
    MOV AX,40
    MOV BX,279
    MOV DX,28
    CALL HLINE
    MOV AX,168
    MOV DX,36
    MOV BX,168
    MOV SI,172
    CALL FILL_RECT                  ; between the two columns
    MOV DI,OFFSET HELP_TEXT
DH_NEXT:
    MOV AX,[DI]
    OR AX,AX
    JZ DH_DONE
    MOV DX,[DI+2]
    MOV CL,[DI+4]
    MOV SI,[DI+6]
    CALL DRAW_TEXT
    ADD DI,8
    JMP DH_NEXT
DH_DONE:
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_HELP_BG ENDP

; AL = item of the list screen.  Selected: lighter face and a gold
; marker.  Unusable now: dimmed label.  On the right a key name in gold,
; or "coming" for a reserved mode.
DRAW_ITEM PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH ES
    MOV CX,VGA_SEG
    MOV ES,CX
    MOV BP,AX                       ; BP low byte = item number
    CALL ITEM_PTR
    MOV CL,C_BTN
    CMP AL,LIST_SEL
    JNE DIT_FACE
    MOV CL,C_BTN_HOT
DIT_FACE:
    MOV AX,[DI]
    MOV DX,[DI+2]
    MOV BX,[DI+4]
    MOV SI,[DI+6]
    INC DX
    DEC SI
    CALL FILL_RECT                  ; rounded corners as on the panel
    INC AX
    DEC BX
    MOV DX,[DI+2]
    CALL HLINE
    MOV DX,[DI+6]
    CALL HLINE
    MOV DX,[DI+2]
    INC DX                          ; text row
    CMP SCREEN,SCR_AI
    JNE DIT_GENERIC
    ADD DX,2
    MOV AX,BP
    CMP AL,5
    JA DIT_GENERIC
    MOV CL,C_TEXT
    CMP AL,PICK_LEVEL
    JE DIT_ACTIVE
    CMP AL,PICK_SIDE
    JNE DIT_FOCUS
DIT_ACTIVE:
    PUSH DX
    MOV CL,C_GOLD
    MOV AX,[DI]
    INC AX
    MOV BX,[DI+4]
    DEC BX
    MOV DX,[DI+6]
    CALL HLINE
    POP DX
DIT_FOCUS:
    MOV AX,BP
    CMP AL,LIST_SEL
    JNE DIT_CENTER
    MOV AX,[DI]
    ADD AX,3
    MOV SI,OFFSET T_ARROW
    CALL DRAW_TEXT
DIT_CENTER:
    MOV SI,[DI+8]
    CALL TEXT_WIDTH
    MOV AX,[DI]
    ADD AX,[DI+4]
    SUB AX,BX
    SHR AX,1
    CALL DRAW_TEXT
    JMP SHORT DIT_DONE
DIT_GENERIC:
    MOV AX,BP
    CMP AL,LIST_SEL
    JNE DIT_LABEL
    MOV AX,[DI]
    ADD AX,4
    MOV CL,C_GOLD
    MOV SI,OFFSET T_ARROW
    CALL DRAW_TEXT
DIT_LABEL:
    MOV CL,C_TEXT
    CALL ITEM_ON
    JC DIT_LCOL
    MOV CL,C_OFF
DIT_LCOL:
    MOV AX,[DI]
    ADD AX,14
    MOV SI,[DI+8]
    CALL DRAW_TEXT
    MOV SI,[DI+10]
    OR SI,SI
    JZ DIT_DONE
    CMP WORD PTR [DI+12],0
    JNE DIT_KEY
    MOV CL,C_SOON                   ; reserved mode
    JMP SHORT DIT_TAG
DIT_KEY:
    CMP CL,C_OFF
    JE DIT_TAG                      ; key of an unusable item: dimmed too
    MOV CL,C_GOLD
DIT_TAG:
    CALL TEXT_WIDTH                 ; BX = width, right-aligned
    MOV AX,[DI+4]
    SUB AX,3
    SUB AX,BX
    CALL DRAW_TEXT
DIT_DONE:
    POP ES
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_ITEM ENDP

; Bottom line of the main menu and the mode list: a message, else (main
; menu with a game) mode, moves and side to move, else the keys.
DRAW_FOOTER PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    CMP SCREEN,SCR_HELP
    JNE DF_GO
    RET
DF_GO:
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    MOV AX,8
    MOV DX,FOOT_Y
    MOV BX,311
    MOV SI,FOOT_Y+15
    MOV CL,C_PANEL
    CALL FILL_RECT
    MOV CL,C_GOLD
    CMP SCREEN,SCR_BOOK
    JB DF_NORMAL
    CALL BOOK_FOOT
    JMP SHORT DF_SHOW
DF_NORMAL:
    MOV SI,OFFSET T_CONFIRM
    CMP MENU_MSG,MSG_CONFIRM
    JE DF_SHOW
    CMP MENU_MSG,MSG_SOON
    JNE DF_STATE
    CALL FOOT_SOON
    JMP SHORT DF_SHOW
DF_STATE:
    MOV CL,C_DIM
    MOV SI,OFFSET T_AIHINT
    CMP SCREEN,SCR_AI
    JE DF_SHOW
    MOV SI,OFFSET T_HINT
    CMP SCREEN,SCR_MENU
    JNE DF_SHOW
    CMP GAME_ON,0
    JE DF_SHOW
    MOV CL,C_TEXT                   ; the game waiting behind the menu
    CALL FOOT_GAME
DF_SHOW:
    MOV DX,FOOT_Y
    CALL CENTRE_X
    POP ES
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_FOOTER ENDP

; FOOT_BUF = "<selected mode> coming"; SI -> FOOT_BUF.
FOOT_SOON PROC NEAR
    PUSH AX
    PUSH DI
    MOV AL,LIST_SEL
    CALL ITEM_PTR
    MOV SI,[DI+8]
    MOV DI,OFFSET FOOT_BUF
    CALL APPEND
    MOV SI,OFFSET T_SPACE
    CALL APPEND
    MOV SI,OFFSET T_SOON
    CALL APPEND
    MOV SI,OFFSET FOOT_BUF
    POP DI
    POP AX
    RET
FOOT_SOON ENDP

; FOOT_BUF = mode of the game, moves played, side to move (or the
; winner); SI -> FOOT_BUF.
FOOT_GAME PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DI
    MOV DI,OFFSET FOOT_BUF
    MOV BL,GAME_MODE
    XOR BH,BH
    MOV CL,4
    SHL BX,CL
    MOV SI,MODE_ITEMS[BX+8]         ; the mode as named in the mode list
    CMP SANDBOX,0
    JE FG_MODE
    MOV SI,OFFSET T_SANDBOX         ; or the sandbox opened from it
FG_MODE:
    CALL APPEND
    CMP SANDBOX,0
    JNE FG_MOVES
    CMP GAME_MODE,MODE_PUZZLE
    JE FG_PUZZLE
    CMP GAME_MODE,MODE_AI
    JNE FG_MOVES
    MOV BL,AI_LEVEL                 ; and the computer's level
    XOR BH,BH
    SHL BX,1
    MOV SI,T_LEVEL[BX]
    CALL APPEND
    JMP SHORT FG_MOVES
FG_PUZZLE:
    MOV BYTE PTR [DI],' '           ; an endgame: and its level
    MOV BYTE PTR [DI+1],GLYPH_TAG+G_DI
    ADD DI,2
    MOV AL,PZ_LEVEL
    XOR AH,AH
    CALL APPEND_NUM
    MOV BYTE PTR [DI],GLYPH_TAG+G_GUAN
    MOV BYTE PTR [DI+1],0
    INC DI
FG_MOVES:
    MOV SI,OFFSET T_MOVED           ; moves played,
    MOV AX,PLY
    CMP SANDBOX,0
    JE FG_COUNT
    MOV SI,OFFSET T_TRIED           ; or moves tried in the sandbox
    SUB AX,SB_START
FG_COUNT:
    CALL APPEND
    CALL APPEND_NUM
    MOV SI,OFFSET T_STEPS
    CALL APPEND
    CMP GAME_STATE,ST_MATE
    JAE FG_OVER
    MOV SI,OFFSET T_RTURN
    CMP SIDE,0
    JE FG_TURN
    MOV SI,OFFSET T_BTURN
    JMP SHORT FG_TURN
FG_OVER:
    MOV SI,OFFSET T_BWIN
    CMP GAME_STATE,ST_RED_LONG
    JE FG_TURN
    CMP GAME_STATE,ST_BLK_LONG
    JE FG_RED_WIN
    CMP SIDE,0
    JE FG_TURN
FG_RED_WIN:
    MOV SI,OFFSET T_RWIN
FG_TURN:
    CALL APPEND
    MOV SI,OFFSET FOOT_BUF
    POP DI
    POP CX
    POP BX
    POP AX
    RET
FOOT_GAME ENDP

; Text centred on the screen: DX = y, CL = colour, SI -> string.
CENTRE_X PROC NEAR
    PUSH AX
    PUSH BX
    CALL TEXT_WIDTH
    SHR BX,1
    MOV AX,160
    SUB AX,BX
    CALL DRAW_TEXT
    POP BX
    POP AX
    RET
CENTRE_X ENDP

; Copy the string at SI to DI; DI is left on its closing zero.
APPEND PROC NEAR
    PUSH AX
    PUSH SI
AP_NEXT:
    MOV AL,[SI]
    MOV [DI],AL
    OR AL,AL
    JZ AP_DONE
    INC SI
    INC DI
    JMP AP_NEXT
AP_DONE:
    POP SI
    POP AX
    RET
APPEND ENDP

; AX = number, written in decimal at DI; DI is left on the closing zero.
APPEND_NUM PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    MOV BX,10
    XOR CX,CX
AN_DIVIDE:
    XOR DX,DX
    DIV BX
    PUSH DX
    INC CX
    OR AX,AX
    JNZ AN_DIVIDE
AN_DIGIT:
    POP AX
    ADD AL,'0'
    MOV [DI],AL
    INC DI
    LOOP AN_DIGIT
    MOV BYTE PTR [DI],0
    POP DX
    POP CX
    POP BX
    POP AX
    RET
APPEND_NUM ENDP

    INCLUDE YJSHELF.INC
    INCLUDE YJPZLIST.INC
RESSEG ENDS
    END
