; YJPZLIST.INC - the list of endgame challenges, included in YJMENU.ASM.
; One line per level: "<di> n <guan>" and the level's name, on the right
; "<tong guo>" once it has been passed.  The first level not yet passed is
; selected when the list opens.  The move limit shows on the board
; ("<yi zou> 0/2 <bu>").
    EXTRN PZ_LEVEL:BYTE,PZ_DONE:WORD,PZ_NAMES:WORD
PZ_LINES    EQU 6                   ; = PZ_COUNT in YJPUZZLE.INC (tests check it)
T_PASSED    DB GLYPH_X,G_TONG,GLYPH_X,G_GUO_P,0
PZ_TITLES   DB PZ_LINES*16 DUP(0)   ; "<di> n <guan> <name>", put together
PZ_LABELS   DB PZ_LINES*12 DUP(0)   ; by DRAW_PZ_BG
PZ_ITEMS    DW 20,36,299,53,    PZ_TITLES,PZ_LABELS,START_PUZZLE,0
            DW 20,55,299,72,    PZ_TITLES+16,PZ_LABELS+12,START_PUZZLE,0
            DW 20,74,299,91,    PZ_TITLES+32,PZ_LABELS+24,START_PUZZLE,0
            DW 20,93,299,110,   PZ_TITLES+48,PZ_LABELS+36,START_PUZZLE,0
            DW 20,112,299,129,  PZ_TITLES+64,PZ_LABELS+48,START_PUZZLE,0
            DW 20,131,299,148,  PZ_TITLES+80,PZ_LABELS+60,START_PUZZLE,0
            DW 20,152,299,169,  T_BACK,T_ESC,ACT_PZ_BACK,0

; Mode list, Endgames: the list, the first level not yet passed selected.
OPEN_PUZZLES PROC NEAR
    MOV SCREEN,SCR_PUZZLE
    MOV AL,1
    MOV BX,PZ_DONE
OPZ_FIND:
    TEST BX,1
    JZ OPZ_SHOW
    SHR BX,1
    INC AL
    CMP AL,PZ_LINES
    JBE OPZ_FIND
    MOV AL,1                        ; all passed: from the first again
OPZ_SHOW:
    JMP SHOW_LIST
OPEN_PUZZLES ENDP

ACT_PZ_BACK PROC NEAR               ; Back: the mode list, Endgames selected
    MOV SCREEN,SCR_MODES
    MOV AL,MODE_PUZZLE+1
    JMP SHOW_LIST
ACT_PZ_BACK ENDP

; AL = item = level.  The player takes Red, the computer defends Black at
; the advanced level.  An unfinished game asks first, as a new game does.
START_PUZZLE PROC NEAR
    CALL ASK_FIRST
    JC SPZ_RET
    MOV PZ_LEVEL,AL
    MOV AI_LEVEL,2
    MOV AI_SIDE,BLACK
    MOV AL,MODE_PUZZLE
    JMP BEGIN_GAME                  ; RESET_GAME loads the level
SPZ_RET:
    RET
START_PUZZLE ENDP

; Title, and the texts on the left and on the right of every level.
DRAW_PZ_BG PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    PUSH DI
    MOV SI,OFFSET T_PUZZLE
    CALL LIST_TITLE
    MOV DI,OFFSET PZ_LABELS
    XOR BX,BX
DPB_NEXT:
    PUSH DI
    MOV DI,BX                       ; left: "<di> n <guan> <name>"
    MOV CL,4
    SHL DI,CL
    ADD DI,OFFSET PZ_TITLES
    MOV BYTE PTR [DI],GLYPH_TAG+G_DI
    MOV AL,BL
    ADD AL,'1'
    MOV [DI+1],AL
    MOV BYTE PTR [DI+2],GLYPH_TAG+G_GUAN
    MOV BYTE PTR [DI+3],' '
    ADD DI,4
    PUSH BX
    SHL BX,1
    MOV SI,PZ_NAMES[BX]
    POP BX
    CALL APPEND
    POP DI
    PUSH DI                         ; right: "passed", or nothing
    MOV BYTE PTR [DI],0
    MOV CL,BL
    MOV AX,1
    SHL AX,CL
    TEST PZ_DONE,AX
    JZ DPB_SKIP
    MOV SI,OFFSET T_PASSED
    CALL APPEND
DPB_SKIP:
    POP DI
    ADD DI,12
    INC BX
    CMP BX,PZ_LINES
    JB DPB_NEXT
    POP DI
    POP SI
    POP CX
    POP BX
    POP AX
    RET
DRAW_PZ_BG ENDP
