; YJMAIN.ASM - YIJIAN installer, the part of the program that is not
; kept in memory.
;   YIJIAN      install, then F12 at the DOS prompt shows/hides the board
;   YIJIAN /P   install and open the main menu at once (for the launcher)
;   YIJIAN /S   status of the installed copy (position as FEN, clocks ...)
;   YIJIAN /U   remove the installed copy
;   YIJIAN /?   help
; Exit codes: 0 done, 1 already installed / not installed, 2 error.
;
; Segment order matters: everything in class 'RES' (RESSEG from all
; modules, then the empty RESEND) comes first and is what stays resident.
    INCLUDE YJDEFS.INC

RESSEG SEGMENT PARA PUBLIC 'RES'
    EXTRN SIGNATURE:BYTE,OLD_INT9:DWORD,OLD_INT1C:DWORD
    EXTRN NEW_INT9:FAR,NEW_INT1C:FAR,RES_API:FAR,FONT16:DWORD
    EXTRN BOOK_PATH:BYTE,BOOK_GEN:WORD,BOOK_VALID:BYTE
    EXTRN BOOK_DATA:BYTE,BOOK_DIRTY:BYTE,BOOK_IO:BYTE
    EXTRN VISIBLE:BYTE,SIDE:BYTE,PLY:WORD,GAME_STATE:BYTE
    EXTRN LAST_FROM:BYTE,LAST_TO:BYTE,CLOCK:WORD,POP_TICKS:BYTE
    EXTRN SCREEN:BYTE,GAME_ON:BYTE,GAME_MODE:BYTE,SANDBOX:BYTE,SB_START:WORD
    EXTRN AI_LEVEL:BYTE,AI_SIDE:BYTE,PZ_LEVEL:BYTE,PZ_DONE:WORD
RESSEG ENDS

POP_DELAY   EQU 9                   ; YIJIAN /P: half a second, the DOS
                                    ; prompt is back on the screen by then

RESEND SEGMENT PARA PUBLIC 'RES'    ; marks the end of the resident part
RESEND ENDS

STACKSEG SEGMENT PARA STACK 'STACK'
    DW 256 DUP(?)
STACKSEG ENDS

CODESEG SEGMENT PARA PUBLIC 'CODE'
    ASSUME CS:CODESEG,DS:CODESEG,SS:STACKSEG

PSP_SEG     DW 0
RES_SEG     DW 0                    ; segment of the installed copy, 0 = none
API_PTR     DD 0                    ; RES_API of the installed copy
POP_AT_ONCE DB 0                    ; /P given
ST_VISIBLE  DB 0
ST_SCREEN   DB 0
ST_GAME_ON  DB 0
ST_MODE     DB 0
ST_SANDBOX  DB 0
ST_LEVEL    DB 0
ST_AISIDE   DB 0
ST_PZLEVEL  DB 0
ST_PZDONE   DW 0
ST_TRIED    DW 0
ST_SIDE     DB 0
ST_STATE    DB 0
ST_FROM     DB 0
ST_TO       DB 0
ST_PLY      DW 0
ST_CLOCK    DW 0,0
FEN_OUT     DB 100 DUP(0)

MSG_BANNER  DB 'YIJIAN 1.0 - pop-up Chinese chess (xiangqi) for DOS, 8086 assembly',13,10,'$'
MSG_INSTALL DB 'Installed. Press F12 at the DOS prompt to open YIJIAN, F12 again to hide it.',13,10
            DB 'The main menu comes first: New game, then Two players or Computer.',13,10
            DB '  Arrows   move the cursor        Enter/Space  select a piece, then its target',13,10
            DB '  Esc      cancel the selection   U/Backspace  take back a move',13,10
            DB '  M        main menu              N            new game (press twice)',13,10
            DB '  T        sandbox: try moves     R            back to where the sandbox began',13,10
            DB '  Mouse    click a piece, then its target; right button cancels;',13,10
            DB '           the buttons on the right do U, M, T, Esc and F12',13,10
            DB 'YIJIAN /S shows the game status, YIJIAN /U removes the program.',13,10,'$'
MSG_HELP    DB 'YIJIAN /W writes pending records. /A watches until F12.',13,10
            DB 'Usage: YIJIAN      install; then F12 shows and hides the board',13,10
            DB '       YIJIAN /P   install and open the main menu at once',13,10
            DB '       YIJIAN /S   status of the installed copy',13,10
            DB '       YIJIAN /U   remove the installed copy from memory',13,10
            DB '       YIJIAN /?   this help',13,10,'$'
MSG_BADOPT  DB 'Unknown option. Type YIJIAN /? for help.',13,10,'$'
MSG_ALREADY DB 'YIJIAN is already installed. Press F12 to play, or YIJIAN /U to remove it.',13,10,'$'
MSG_NOTINST DB 'YIJIAN is not installed (or another program hooked INT 09H after it).',13,10,'$'
MSG_BLOCKED DB 'Cannot remove YIJIAN: another program hooked INT 09H or INT 1CH after it.',13,10,'$'
MSG_REMOVED DB 'YIJIAN removed. INT 09H and INT 1CH restored, memory released.',13,10,'$'
MSG_NOFREE  DB 'Vectors restored, but DOS could not release the memory.',13,10,'$'
MSG_AT      DB 'YIJIAN is installed at segment $'
MSG_BOARD   DB 'Board      : $'
MSG_SHOWN   DB 'shown, $'
MSG_HIDDEN  DB 'hidden',13,10,'$'
SCREEN_NAME DW MSG_SC_GAME,MSG_SC_MENU,MSG_SC_MODES,MSG_SC_HELP     ; SCR_ order
            DW MSG_SC_AI,MSG_SC_BOOK,MSG_SC_BOOK,MSG_SC_PZ
MSG_SC_PZ   DB 'endgame list',13,10,'$'
MSG_SC_BOOK DB 'saved games',13,10,'$'
MSG_SC_GAME DB 'game',13,10,'$'
MSG_SC_MENU DB 'main menu',13,10,'$'
MSG_SC_MODES DB 'mode list',13,10,'$'
MSG_SC_HELP DB 'help page',13,10,'$'
MSG_SC_AI   DB 'levels against the computer',13,10,'$'
MSG_MODE    DB 'Mode       : $'
MSG_NOGAME  DB 'no game started yet, F12 opens the main menu',13,10,'$'
MODE_NAME   DW MSG_MD_TWO,MSG_MD_AI,MSG_MD_REPLAY,MSG_MD_PUZZLE     ; MODE_ order
MSG_MD_TWO  DB 'two players at one keyboard',13,10,'$'
MSG_MD_AI   DB 'against the computer$'          ; level and side follow
MSG_LV_BEG  DB ', beginner$'
MSG_LV_INT  DB ', intermediate$'
MSG_LV_ADV  DB ', advanced$'
MSG_AI_RED  DB ', computer plays Red',13,10,'$'
MSG_AI_BLACK DB ', computer plays Black',13,10,'$'
MSG_MD_REPLAY DB 'replay of a saved game',13,10,'$'
MSG_MD_PUZZLE DB 'endgame challenge$'        ; its level follows
MSG_PZ_LEVEL DB ', level $'
MSG_PZ_DONE DB 'Endgames   : passed$'
MSG_PZ_NONE DB ' none$'
MSG_SANDBOX DB 'Sandbox    : $'
MSG_SB_NO   DB 'no',13,10,'$'
MSG_SB_YES  DB 'yes, trial moves: $'
MSG_TOMOVE  DB 'To move    : $'
MSG_RED     DB 'Red',13,10,'$'
MSG_BLACK   DB 'Black',13,10,'$'
MSG_MOVES   DB 'Moves      : $'
MSG_STATE   DB 'State      : $'
MSG_S_PLAY  DB 'playing',13,10,'$'
MSG_S_CHECK DB 'check',13,10,'$'
MSG_S_MATE  DB 'checkmate',13,10,'$'
MSG_S_RLONG DB 'Red loses by perpetual check',13,10,'$'
MSG_S_BLONG DB 'Black loses by perpetual check',13,10,'$'
MSG_S_STALE DB 'stalemate (no legal move)',13,10,'$'
MSG_LAST    DB 'Last move  : $'
MSG_NONE    DB 'none',13,10,'$'
MSG_CLOCKS  DB 'Clocks     : Red $'
MSG_CLOCKB  DB '  Black $'
MSG_MOUSE   DB 'Mouse      : $'
MSG_M_YES   DB 'INT 33H driver found, the board takes mouse clicks',13,10,'$'
MSG_M_NO    DB 'no INT 33H driver, keyboard only',13,10,'$'
MSG_FEN     DB 'FEN        : $'
MSG_CRLF    DB 13,10,'$'

START:
    MOV AX,CODESEG
    MOV DS,AX
    MOV PSP_SEG,ES
    CLD
    CALL READ_OPTION
    CMP AL,0
    JE INSTALL
    CMP AL,'U'
    JNE NOT_U
    JMP UNINSTALL
NOT_U:
    CMP AL,'S'
    JNE NOT_S
    JMP STATUS
NOT_S:
    CMP AL,'P'
    JNE NOT_P
    MOV POP_AT_ONCE,1
    JMP SHORT INSTALL
NOT_P:
    CMP AL,'A'
    JE DO_WRITER
    CMP AL,'W'
    JNE CHECK_HELP
DO_WRITER:
    JMP BOOK_WRITER
CHECK_HELP:
    CMP AL,'?'
    JNE BAD_OPTION
    MOV DX,OFFSET MSG_BANNER
    CALL PRINT
    MOV DX,OFFSET MSG_HELP
    CALL PRINT
    MOV AL,0
    JMP EXIT_CODE
BAD_OPTION:
    MOV DX,OFFSET MSG_BADOPT
    CALL PRINT
    MOV AL,2
    JMP EXIT_CODE

; ------------------------------------------------------------------
INSTALL:
    CALL FIND_RESIDENT
    CMP RES_SEG,0
    JE INS_GO
    MOV DX,OFFSET MSG_ALREADY
    CALL PRINT
    MOV AL,1
    JMP EXIT_CODE
INS_GO:
    CALL BOOK_READ
    MOV AX,1130H                    ; ES:BP = 8x16 character font
    MOV BH,06H
    INT 10H
    MOV CX,ES
    MOV AX,RESSEG
    MOV ES,AX
    MOV WORD PTR ES:FONT16,BP
    MOV WORD PTR ES:FONT16+2,CX
    MOV AH,7
    CALL RES_API                    ; rules tables and the opening position
    CMP POP_AT_ONCE,0
    JE INS_HOOK
    MOV AX,RESSEG                   ; the timer opens the menu a moment
    MOV ES,AX                       ; after we are back at the prompt
    MOV BYTE PTR ES:POP_TICKS,POP_DELAY
INS_HOOK:
    MOV AX,3509H
    INT 21H
    MOV CX,ES
    MOV AX,RESSEG
    MOV ES,AX
    MOV WORD PTR ES:OLD_INT9,BX
    MOV WORD PTR ES:OLD_INT9+2,CX
    MOV AX,351CH
    INT 21H
    MOV CX,ES
    MOV AX,RESSEG
    MOV ES,AX
    MOV WORD PTR ES:OLD_INT1C,BX
    MOV WORD PTR ES:OLD_INT1C+2,CX
    PUSH DS
    MOV AX,RESSEG
    MOV DS,AX
    MOV DX,OFFSET NEW_INT9
    MOV AX,2509H
    INT 21H
    MOV DX,OFFSET NEW_INT1C
    MOV AX,251CH
    INT 21H
    POP DS
    MOV DX,OFFSET MSG_BANNER
    CALL PRINT
    MOV DX,OFFSET MSG_INSTALL
    CALL PRINT
    MOV ES,PSP_SEG                  ; the environment is not needed any more
    MOV AX,ES:[2CH]
    OR AX,AX
    JZ INS_NO_ENV
    PUSH ES
    MOV ES,AX
    MOV AH,49H
    INT 21H
    POP ES
    MOV WORD PTR ES:[2CH],0
INS_NO_ENV:
    MOV DX,RESEND                   ; keep PSP .. end of the resident part
    SUB DX,PSP_SEG
    MOV AX,3100H
    INT 21H

; ------------------------------------------------------------------
UNINSTALL:
    CALL FIND_RESIDENT
    CMP RES_SEG,0
    JNE UN_FOUND
    MOV DX,OFFSET MSG_NOTINST
    CALL PRINT
    MOV AL,1
    JMP EXIT_CODE
UN_FOUND:
    MOV AX,351CH
    INT 21H
    MOV AX,ES
    CMP AX,RES_SEG
    JNE UN_BLOCKED
    CMP BX,OFFSET NEW_INT1C
    JE UN_GO
UN_BLOCKED:
    MOV DX,OFFSET MSG_BLOCKED
    CALL PRINT
    MOV AL,2
    JMP EXIT_CODE
UN_GO:
    CALL BOOK_FLUSH
    JNC UN_SAVED
    JMP BOOK_ERROR
UN_SAVED:
    MOV AH,0
    CALL DWORD PTR API_PTR          ; hide the board, silence the speaker
    CLI
    MOV ES,RES_SEG
    PUSH DS
    LDS DX,DWORD PTR ES:OLD_INT9
    MOV AX,2509H
    INT 21H
    LDS DX,DWORD PTR ES:OLD_INT1C
    MOV AX,251CH
    INT 21H
    POP DS
    STI
    MOV AX,RES_SEG
    SUB AX,10H                      ; its PSP sits just below RESSEG
    MOV ES,AX
    MOV AH,49H
    INT 21H
    JC UN_NOFREE
    MOV DX,OFFSET MSG_REMOVED
    CALL PRINT
    MOV AL,0
    JMP EXIT_CODE
UN_NOFREE:
    MOV DX,OFFSET MSG_NOFREE
    CALL PRINT
    MOV AL,2
    JMP EXIT_CODE

; ------------------------------------------------------------------
STATUS:
    CALL FIND_RESIDENT
    CMP RES_SEG,0
    JNE ST_FOUND
    MOV DX,OFFSET MSG_NOTINST
    CALL PRINT
    MOV AL,1
    JMP EXIT_CODE
ST_FOUND:
    MOV ES,RES_SEG
    CLI                             ; one consistent snapshot
    MOV AL,ES:VISIBLE
    MOV ST_VISIBLE,AL
    MOV AL,ES:SCREEN
    MOV ST_SCREEN,AL
    MOV AL,ES:GAME_ON
    MOV ST_GAME_ON,AL
    MOV AL,ES:GAME_MODE
    MOV ST_MODE,AL
    MOV AL,ES:SANDBOX
    MOV ST_SANDBOX,AL
    MOV AL,ES:AI_LEVEL
    MOV ST_LEVEL,AL
    MOV AL,ES:AI_SIDE
    MOV ST_AISIDE,AL
    MOV AL,ES:PZ_LEVEL
    MOV ST_PZLEVEL,AL
    MOV AX,ES:PZ_DONE
    MOV ST_PZDONE,AX
    MOV AX,ES:PLY
    SUB AX,ES:SB_START
    MOV ST_TRIED,AX
    MOV AL,ES:SIDE
    MOV ST_SIDE,AL
    MOV AL,ES:GAME_STATE
    MOV ST_STATE,AL
    MOV AL,ES:LAST_FROM
    MOV ST_FROM,AL
    MOV AL,ES:LAST_TO
    MOV ST_TO,AL
    MOV AX,ES:PLY
    MOV ST_PLY,AX
    MOV AX,ES:CLOCK
    MOV ST_CLOCK,AX
    MOV AX,ES:CLOCK+2
    MOV ST_CLOCK+2,AX
    PUSH DS
    POP ES
    MOV DI,OFFSET FEN_OUT
    MOV AH,2
    CALL DWORD PTR API_PTR
    STI
    MOV DX,OFFSET MSG_AT
    CALL PRINT
    MOV AX,RES_SEG
    CALL PRINT_HEX4
    MOV DX,OFFSET MSG_CRLF
    CALL PRINT
    MOV DX,OFFSET MSG_BOARD
    CALL PRINT
    MOV DX,OFFSET MSG_HIDDEN
    CMP ST_VISIBLE,0
    JE ST_P1
    MOV DX,OFFSET MSG_SHOWN         ; shown, and which screen
    CALL PRINT
    MOV BL,ST_SCREEN
    XOR BH,BH
    SHL BX,1
    MOV DX,SCREEN_NAME[BX]
ST_P1:
    CALL PRINT
    MOV DX,OFFSET MSG_MODE
    CALL PRINT
    MOV DX,OFFSET MSG_NOGAME
    CMP ST_GAME_ON,0
    JE ST_P1M
    MOV BL,ST_MODE
    XOR BH,BH
    SHL BX,1
    MOV DX,MODE_NAME[BX]
ST_P1M:
    CALL PRINT
    CMP ST_GAME_ON,0
    JE ST_P1A
    CMP ST_MODE,MODE_AI
    JNE ST_P1PZ
    MOV DX,OFFSET MSG_LV_BEG        ; against the computer: level and side
    CMP ST_LEVEL,0
    JE ST_P1L
    MOV DX,OFFSET MSG_LV_INT
    CMP ST_LEVEL,1
    JE ST_P1L
    MOV DX,OFFSET MSG_LV_ADV
ST_P1L:
    CALL PRINT
    MOV DX,OFFSET MSG_AI_RED
    CMP ST_AISIDE,0
    JE ST_P1C
    MOV DX,OFFSET MSG_AI_BLACK
ST_P1C:
    CALL PRINT
    JMP SHORT ST_P1A
ST_P1PZ:
    CMP ST_MODE,MODE_PUZZLE         ; an endgame: its level
    JNE ST_P1A
    MOV DX,OFFSET MSG_PZ_LEVEL
    CALL PRINT
    MOV AL,ST_PZLEVEL
    XOR AH,AH
    CALL PRINT_DEC
    MOV DX,OFFSET MSG_CRLF
    CALL PRINT
ST_P1A:
    MOV DX,OFFSET MSG_SANDBOX
    CALL PRINT
    MOV DX,OFFSET MSG_SB_NO
    CMP ST_SANDBOX,0
    JE ST_P1S
    MOV DX,OFFSET MSG_SB_YES
    CALL PRINT
    MOV AX,ST_TRIED
    CALL PRINT_DEC
    MOV DX,OFFSET MSG_CRLF
ST_P1S:
    CALL PRINT
    MOV DX,OFFSET MSG_TOMOVE
    CALL PRINT
    MOV DX,OFFSET MSG_RED
    CMP ST_SIDE,0
    JE ST_P2
    MOV DX,OFFSET MSG_BLACK
ST_P2:
    CALL PRINT
    MOV DX,OFFSET MSG_MOVES
    CALL PRINT
    MOV AX,ST_PLY
    CALL PRINT_DEC
    MOV DX,OFFSET MSG_CRLF
    CALL PRINT
    MOV DX,OFFSET MSG_STATE
    CALL PRINT
    MOV AL,ST_STATE
    MOV DX,OFFSET MSG_S_PLAY
    CMP AL,ST_CHECK
    JNE ST_P3
    MOV DX,OFFSET MSG_S_CHECK
ST_P3:
    CMP AL,ST_MATE
    JNE ST_P4
    MOV DX,OFFSET MSG_S_MATE
ST_P4:
    CMP AL,ST_STALE
    JNE ST_P5
    MOV DX,OFFSET MSG_S_STALE
ST_P5:
    CMP AL,ST_RED_LONG
    JNE ST_NOT_RED
    MOV DX,OFFSET MSG_S_RLONG
ST_NOT_RED:
    CMP AL,ST_BLK_LONG
    JNE ST_PRINT_STATE
    MOV DX,OFFSET MSG_S_BLONG
ST_PRINT_STATE:
    CALL PRINT
    MOV DX,OFFSET MSG_LAST
    CALL PRINT
    CMP ST_FROM,NO_SQ
    JNE ST_P6
    MOV DX,OFFSET MSG_NONE
    CALL PRINT
    JMP SHORT ST_P7
ST_P6:
    MOV AL,ST_FROM
    CALL PRINT_SQUARE
    MOV AL,ST_TO
    CALL PRINT_SQUARE
    MOV DX,OFFSET MSG_CRLF
    CALL PRINT
ST_P7:
    MOV DX,OFFSET MSG_CLOCKS
    CALL PRINT
    MOV AX,ST_CLOCK
    CALL PRINT_CLOCK
    MOV DX,OFFSET MSG_CLOCKB
    CALL PRINT
    MOV AX,ST_CLOCK+2
    CALL PRINT_CLOCK
    MOV DX,OFFSET MSG_CRLF
    CALL PRINT
    MOV DX,OFFSET MSG_PZ_DONE       ; endgame levels passed
    CALL PRINT
    MOV DX,OFFSET MSG_PZ_NONE
    CMP ST_PZDONE,0
    JNE ST_PZ_LIST
    CALL PRINT
    JMP SHORT ST_PZ_END
ST_PZ_LIST:
    MOV BX,ST_PZDONE
    MOV AX,1
ST_PZ_BIT:
    SHR BX,1
    JNC ST_PZ_NEXT
    PUSH AX
    MOV DL,' '
    MOV AH,02H
    INT 21H
    POP AX
    CALL PRINT_DEC
ST_PZ_NEXT:
    INC AX
    OR BX,BX
    JNZ ST_PZ_BIT
ST_PZ_END:
    MOV DX,OFFSET MSG_CRLF
    CALL PRINT
    MOV DX,OFFSET MSG_MOUSE
    CALL PRINT
    MOV DX,OFFSET MSG_M_YES
    CALL HAS_MOUSE
    JNC ST_P8
    MOV DX,OFFSET MSG_M_NO
ST_P8:
    CALL PRINT
    MOV DX,OFFSET MSG_FEN
    CALL PRINT
    MOV SI,OFFSET FEN_OUT
ST_FEN:
    LODSB
    OR AL,AL
    JZ ST_FEN_END
    MOV DL,AL
    MOV AH,02H
    INT 21H
    JMP ST_FEN
ST_FEN_END:
    MOV DX,OFFSET MSG_CRLF
    CALL PRINT
    MOV AL,0
    JMP EXIT_CODE

EXIT_CODE:
    MOV AH,4CH
    INT 21H

; ------------------------------------------------------------------
; Helpers
; ------------------------------------------------------------------

; AL = 0 (no option), 'U', 'S', '?' or 'X' (unknown)
READ_OPTION PROC NEAR
    PUSH CX
    PUSH SI
    PUSH ES
    MOV ES,PSP_SEG
    MOV SI,81H
    MOV CL,ES:[80H]
    XOR CH,CH
RO_SKIP:
    JCXZ RO_NONE
    MOV AL,ES:[SI]
    INC SI
    DEC CX
    CMP AL,' '
    JE RO_SKIP
    CMP AL,9
    JE RO_SKIP
    CMP AL,'/'
    JE RO_LETTER
    CMP AL,'-'
    JE RO_LETTER
    JMP SHORT RO_BAD
RO_LETTER:
    JCXZ RO_BAD
    MOV AL,ES:[SI]
    CMP AL,'a'
    JB RO_UPPER
    CMP AL,'z'
    JA RO_UPPER
    SUB AL,20H
RO_UPPER:
    CMP AL,'W'
    JE RO_DONE
    CMP AL,'A'
    JE RO_DONE
    CMP AL,'U'
    JE RO_DONE
    CMP AL,'S'
    JE RO_DONE
    CMP AL,'P'
    JE RO_DONE
    CMP AL,'?'
    JE RO_DONE
    CMP AL,'H'
    JNE RO_BAD
    MOV AL,'?'
    JMP SHORT RO_DONE
RO_BAD:
    MOV AL,'X'
    JMP SHORT RO_DONE
RO_NONE:
    XOR AL,AL
RO_DONE:
    POP ES
    POP SI
    POP CX
    RET
READ_OPTION ENDP

; RES_SEG / API_PTR of an installed copy, found through the INT 09H
; vector and the signature.  RES_SEG = 0 when there is none.
FIND_RESIDENT PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI
    PUSH ES
    MOV RES_SEG,0
    MOV AX,3509H
    INT 21H
    CMP BX,OFFSET NEW_INT9
    JNE FR_DONE
    MOV DI,OFFSET SIGNATURE
    MOV SI,DI
    MOV CX,8
    PUSH DS
    MOV AX,RESSEG
    MOV DS,AX
    REPE CMPSB                      ; our signature against the one in memory
    POP DS
    JNE FR_DONE
    MOV RES_SEG,ES
    MOV WORD PTR API_PTR,OFFSET RES_API
    MOV WORD PTR API_PTR+2,ES
FR_DONE:
    POP ES
    POP DI
    POP SI
    POP CX
    POP BX
    POP AX
    RET
FIND_RESIDENT ENDP

; CF = 0 when an INT 33H mouse driver answers function 24H (version).
HAS_MOUSE PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH ES
    MOV AX,3533H
    INT 21H                         ; ES:BX = INT 33H vector
    MOV AX,ES
    OR AX,BX
    JZ HM_NO
    CMP BYTE PTR ES:[BX],0CFH       ; a bare IRET is no driver
    JE HM_NO
    MOV AX,0024H
    XOR BX,BX
    INT 33H
    OR BX,BX
    JZ HM_NO
    CLC
    JMP SHORT HM_DONE
HM_NO:
    STC
HM_DONE:
    POP ES
    POP DX
    POP CX
    POP BX
    POP AX
    RET
HAS_MOUSE ENDP

PRINT PROC NEAR                     ; DX -> '$' string
    PUSH AX
    MOV AH,09H
    INT 21H
    POP AX
    RET
PRINT ENDP

PRINT_CHAR PROC NEAR                ; AL = character
    PUSH AX
    PUSH DX
    MOV DL,AL
    MOV AH,02H
    INT 21H
    POP DX
    POP AX
    RET
PRINT_CHAR ENDP

PRINT_DEC PROC NEAR                 ; AX = unsigned number
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    MOV BX,10
    XOR CX,CX
PD_DIVIDE:
    XOR DX,DX
    DIV BX
    PUSH DX
    INC CX
    OR AX,AX
    JNZ PD_DIVIDE
PD_DIGIT:
    POP AX
    ADD AL,'0'
    CALL PRINT_CHAR
    LOOP PD_DIGIT
    POP DX
    POP CX
    POP BX
    POP AX
    RET
PRINT_DEC ENDP

PRINT_HEX4 PROC NEAR                ; AX as four hex digits
    PUSH AX
    PUSH BX
    PUSH CX
    MOV BX,AX
    MOV CX,4
PH_NEXT:
    PUSH CX
    MOV CL,4
    ROL BX,CL
    POP CX
    MOV AL,BL
    AND AL,0FH
    ADD AL,'0'
    CMP AL,'9'
    JBE PH_OUT
    ADD AL,7
PH_OUT:
    CALL PRINT_CHAR
    LOOP PH_NEXT
    POP CX
    POP BX
    POP AX
    RET
PRINT_HEX4 ENDP

; AL = square -> ICCS coordinate, e.g. h2
PRINT_SQUARE PROC NEAR
    PUSH AX
    PUSH BX
    XOR AH,AH
    MOV BL,16
    DIV BL                          ; AL = rank + 2, AH = file + 2
    MOV BL,AL
    MOV AL,AH
    ADD AL,'a'-2
    CALL PRINT_CHAR
    MOV AL,BL
    ADD AL,'0'-2
    CALL PRINT_CHAR
    POP BX
    POP AX
    RET
PRINT_SQUARE ENDP

; AX = timer ticks -> mm:ss
PRINT_CLOCK PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    MOV CX,10
    MUL CX
    MOV CX,182
    DIV CX                          ; seconds
    XOR DX,DX
    MOV CX,60
    DIV CX                          ; AX = minutes, DX = seconds
    MOV BX,DX
    MOV CL,10
    DIV CL
    ADD AX,3030H
    CALL PRINT_CHAR
    MOV AL,AH
    CALL PRINT_CHAR
    MOV AL,':'
    CALL PRINT_CHAR
    MOV AX,BX
    DIV CL
    ADD AX,3030H
    CALL PRINT_CHAR
    MOV AL,AH
    CALL PRINT_CHAR
    POP DX
    POP CX
    POP BX
    POP AX
    RET
PRINT_CLOCK ENDP

    INCLUDE YJFILES.INC
CODESEG ENDS
    END START
