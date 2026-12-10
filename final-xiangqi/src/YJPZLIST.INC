; YJPZLIST.INC - the list of endgame challenges, included in YJMENU.ASM.
; One line per level: "<di> n <guan>", on the right its length ("<yi bu
; sha>", "<liang bu sha>") and "<tong guo>" once it has been passed.  The
; first level not yet passed is selected when the list opens.
    EXTRN PZ_LEVEL:BYTE,PZ_LIMITS:BYTE,PZ_DONE:WORD
PZ_LINES    EQU 6                   ; = PZ_COUNT in YJPUZZLE.INC (tests check it)
T_PZ1       DB GLYPH_TAG+G_DI,'1',GLYPH_TAG+G_GUAN,0
T_PZ2       DB GLYPH_TAG+G_DI,'2',GLYPH_TAG+G_GUAN,0
T_PZ3       DB GLYPH_TAG+G_DI,'3',GLYPH_TAG+G_GUAN,0
T_PZ4       DB GLYPH_TAG+G_DI,'4',GLYPH_TAG+G_GUAN,0
T_PZ5       DB GLYPH_TAG+G_DI,'5',GLYPH_TAG+G_GUAN,0
T_PZ6       DB GLYPH_TAG+G_DI,'6',GLYPH_TAG+G_GUAN,0
T_PASSED    DB ' ',GLYPH_X,G_TONG,GLYPH_X,G_GUO_P,0
PZ_LABELS   DB PZ_LINES*12 DUP(0)
PZ_ITEMS    DW 70,36,249,53,    T_PZ1,PZ_LABELS,START_PUZZLE,0
            DW 70,55,249,72,    T_PZ2,PZ_LABELS+12,START_PUZZLE,0
            DW 70,74,249,91,    T_PZ3,PZ_LABELS+24,START_PUZZLE,0
            DW 70,93,249,110,   T_PZ4,PZ_LABELS+36,START_PUZZLE,0
            DW 70,112,249,129,  T_PZ5,PZ_LABELS+48,START_PUZZLE,0
            DW 70,131,249,148,  T_PZ6,PZ_LABELS+60,START_PUZZLE,0
            DW 70,152,249,169,  T_BACK,T_ESC,ACT_PZ_BACK,0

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

; Title, and the text on the right of every level.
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
    MOV AL,PZ_LIMITS[BX]
    MOV AH,GLYPH_TAG+G_LIANG        ; "two" of "mate in two"
    CMP AL,2
    JE DPB_COUNT
    MOV AH,AL
    ADD AH,GLYPH_TAG+G_N1-1
DPB_COUNT:
    MOV [DI],AH
    MOV BYTE PTR [DI+1],GLYPH_TAG+G_BU
    MOV BYTE PTR [DI+2],GLYPH_TAG+G_SHA
    MOV BYTE PTR [DI+3],0
    ADD DI,3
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
