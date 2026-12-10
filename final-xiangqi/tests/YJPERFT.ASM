; YJPERFT.ASM - test driver for YJRULE.ASM and YJAI.ASM.  Reads commands
; from standard input (one per line) and prints the results to standard
; output:
;   P <depth> <fen>   PERFT <depth> <leaf nodes>
;   L <fen>           FEN <fen as written back>
;                     STATUS <0 play, 1 check, 2 mate, 3 stalemate>
;                     MOVES <n>
;                     <from><to> <notation bytes in hex>   (n lines)
;                     END
;   A <level> <seed> <fen>
;                     AI <from><to> <score> <nodes> <timer ticks used>
;                     (AI NONE without a legal move)
;   G <red level> <black level> <seed> <max plies> <fen>
;                     the computer plays both sides from <fen>:
;                     GM <from><to> <score> <nodes>   (one line per ply)
;                     GEND <plies> <status of the side to move>
; A FEN that does not load prints ERROR.
    INCLUDE YJDEFS.INC

RESSEG SEGMENT PARA PUBLIC 'RES'
    ASSUME CS:RESSEG,DS:RESSEG,ES:RESSEG
    EXTRN RULE_INIT:NEAR,LOAD_FEN:NEAR,WRITE_FEN:NEAR,GEN_LEGAL:NEAR
    EXTRN MAKE_MOVE:NEAR,UNMAKE_MOVE:NEAR,GAME_STATUS:NEAR,MOVE_NOTE:NEAR
    EXTRN SIDE:BYTE
    EXTRN AI_CHOOSE:NEAR,AI_LEVEL:BYTE,AI_SEED:WORD,AI_SCORE:WORD,AI_NODES:WORD

IN_LEN      DW 0
G_LEVELS    DB 0,0                  ; G: level of Red, of Black
G_MAX       DW 0
G_PLIES     DW 0
T_START     DW 0
TXT_AI      DB 'AI ',0
TXT_NONE    DB 'NONE',0
TXT_GM      DB 'GM ',0
TXT_GEND    DB 'GEND ',0
LINE        DB 128 DUP(0)
FEN_TEXT    DB 128 DUP(0)
NOTE_BUF    DB 16 DUP(0)
LIST        DB 256 DUP(0)
PERFT_BUF   DB 8*256 DUP(0)
TXT_PERFT   DB 'PERFT ',0
TXT_FEN     DB 'FEN ',0
TXT_STATUS  DB 'STATUS ',0
TXT_MOVES   DB 'MOVES ',0
TXT_END     DB 'END',0
TXT_ERROR   DB 'ERROR',0
IN_BUF      DB 30000 DUP(0)

START:
    MOV AX,RESSEG
    MOV DS,AX
    MOV ES,AX
    CLD
    CALL RULE_INIT
    MOV AH,3FH                      ; read all of standard input
    XOR BX,BX
    MOV CX,29999
    MOV DX,OFFSET IN_BUF
    INT 21H
    JNC READ_OK
    XOR AX,AX
READ_OK:
    MOV BX,AX
    MOV IN_BUF[BX],0
    MOV SI,OFFSET IN_BUF
NEXT_LINE:
    CALL GET_LINE                   ; LINE <- next line; CF = 1 at the end
    JC FINISH
    MOV AL,LINE
    CMP AL,'P'
    JE DO_PERFT
    CMP AL,'A'
    JNE NOT_AI
    JMP DO_AI
NOT_AI:
    CMP AL,'G'
    JNE NOT_GAME
    JMP DO_GAME
NOT_GAME:
    CMP AL,'L'
    JNE NEXT_LINE
    JMP DO_LIST
FINISH:
    MOV AX,4C00H
    INT 21H

DO_PERFT:
    MOV DI,OFFSET LINE+1
    CALL SKIP_SPACES
    MOV CL,[DI]                     ; depth: one digit, 1-8
    SUB CL,'0'
    XOR CH,CH
    INC DI
    CALL SKIP_SPACES
    PUSH SI
    MOV SI,DI
    CALL LOAD_FEN
    POP SI
    JNC DP_RUN
    JMP PRINT_ERROR
DP_RUN:
    PUSH SI
    MOV SI,OFFSET TXT_PERFT
    CALL PUT_STR
    MOV AX,CX
    XOR DX,DX
    CALL PUT_DEC32
    MOV AL,' '
    CALL PUT_CHAR
    CALL PERFT
    CALL PUT_DEC32
    CALL NEWLINE
    POP SI
    JMP NEXT_LINE

DO_LIST:
    MOV DI,OFFSET LINE+1
    CALL SKIP_SPACES
    PUSH SI
    MOV SI,DI
    CALL LOAD_FEN
    POP SI
    JNC DL_RUN
    JMP PRINT_ERROR
DL_RUN:
    PUSH SI
    MOV SI,OFFSET TXT_FEN
    CALL PUT_STR
    MOV DI,OFFSET FEN_TEXT
    CALL WRITE_FEN
    MOV SI,OFFSET FEN_TEXT
    CALL PUT_STR
    CALL NEWLINE
    MOV SI,OFFSET TXT_STATUS
    CALL PUT_STR
    CALL GAME_STATUS
    ADD AL,'0'
    CALL PUT_CHAR
    CALL NEWLINE
    MOV DI,OFFSET LIST
    XOR BL,BL
    CALL GEN_LEGAL
    MOV SI,OFFSET TXT_MOVES
    CALL PUT_STR
    MOV AX,CX
    XOR DX,DX
    CALL PUT_DEC32
    CALL NEWLINE
    MOV SI,OFFSET LIST
    JCXZ DL_END
DL_MOVE:
    MOV AL,[SI]
    CALL PUT_SQUARE
    MOV AL,[SI+1]
    CALL PUT_SQUARE
    MOV AX,[SI]
    MOV DI,OFFSET NOTE_BUF
    CALL MOVE_NOTE
DL_NOTE:
    MOV AL,[DI]
    OR AL,AL
    JZ DL_NOTE_END
    PUSH AX
    MOV AL,' '
    CALL PUT_CHAR
    POP AX
    CALL PUT_HEX2
    INC DI
    JMP DL_NOTE
DL_NOTE_END:
    CALL NEWLINE
    ADD SI,2
    LOOP DL_MOVE
DL_END:
    MOV SI,OFFSET TXT_END
    CALL PUT_STR
    CALL NEWLINE
    POP SI
    JMP NEXT_LINE

PRINT_ERROR:
    PUSH SI
    MOV SI,OFFSET TXT_ERROR
    CALL PUT_STR
    CALL NEWLINE
    POP SI
    JMP NEXT_LINE

; A <level> <seed> <fen>: the computer's choice in that position.
DO_AI:
    MOV DI,OFFSET LINE+1
    CALL GET_NUM
    MOV AI_LEVEL,AL
    CALL GET_NUM
    MOV AI_SEED,AX
    CALL SKIP_SPACES
    PUSH SI
    MOV SI,DI
    CALL LOAD_FEN
    POP SI
    JNC DA_RUN
    JMP PRINT_ERROR
DA_RUN:
    PUSH SI
    MOV SI,OFFSET TXT_AI
    CALL PUT_STR
    CALL GET_TICKS
    MOV T_START,AX
    CALL AI_CHOOSE
    JC DA_NONE
    CALL PUT_MOVE_SCORE
    MOV AL,' '
    CALL PUT_CHAR
    CALL GET_TICKS
    SUB AX,T_START
    XOR DX,DX
    CALL PUT_DEC32
    JMP SHORT DA_END
DA_NONE:
    MOV SI,OFFSET TXT_NONE
    CALL PUT_STR
DA_END:
    CALL NEWLINE
    POP SI
    JMP NEXT_LINE

; G <red level> <black level> <seed> <max plies> <fen>: a whole game of the
; computer against itself.
DO_GAME:
    MOV DI,OFFSET LINE+1
    CALL GET_NUM
    MOV G_LEVELS,AL
    CALL GET_NUM
    MOV G_LEVELS+1,AL
    CALL GET_NUM
    MOV AI_SEED,AX
    CALL GET_NUM
    MOV G_MAX,AX
    CALL SKIP_SPACES
    PUSH SI
    MOV SI,DI
    CALL LOAD_FEN
    POP SI
    JNC DG_RUN
    JMP PRINT_ERROR
DG_RUN:
    PUSH SI
    MOV G_PLIES,0
DG_PLY:
    CALL GAME_STATUS
    CMP AL,ST_MATE
    JAE DG_END
    MOV AX,G_PLIES
    CMP AX,G_MAX
    JAE DG_END
    MOV AL,G_LEVELS                 ; the level of the side to move
    CMP SIDE,0
    JE DG_LEVEL
    MOV AL,G_LEVELS+1
DG_LEVEL:
    MOV AI_LEVEL,AL
    CALL AI_CHOOSE
    JC DG_END
    MOV SI,OFFSET TXT_GM
    CALL PUT_STR
    CALL PUT_MOVE_SCORE
    CALL NEWLINE
    CALL MAKE_MOVE
    INC G_PLIES
    JMP DG_PLY
DG_END:
    MOV SI,OFFSET TXT_GEND
    CALL PUT_STR
    MOV AX,G_PLIES
    XOR DX,DX
    CALL PUT_DEC32
    MOV AL,' '
    CALL PUT_CHAR
    CALL GAME_STATUS
    ADD AL,'0'
    CALL PUT_CHAR
    CALL NEWLINE
    POP SI
    JMP NEXT_LINE

; AL = from, AH = to: "<from><to> <score> <nodes>".  AX is kept.
PUT_MOVE_SCORE PROC NEAR
    PUSH AX
    PUSH DX
    CALL PUT_SQUARE
    MOV AL,AH
    CALL PUT_SQUARE
    MOV AL,' '
    CALL PUT_CHAR
    MOV AX,AI_SCORE
    OR AX,AX
    JNS PMS_POSITIVE
    PUSH AX
    MOV AL,'-'
    CALL PUT_CHAR
    POP AX
    NEG AX
PMS_POSITIVE:
    XOR DX,DX
    CALL PUT_DEC32
    MOV AL,' '
    CALL PUT_CHAR
    MOV AX,AI_NODES
    XOR DX,DX
    CALL PUT_DEC32
    POP DX
    POP AX
    RET
PUT_MOVE_SCORE ENDP

; DI -> text: skips spaces and reads an unsigned decimal number into AX;
; DI is left after it.
GET_NUM PROC NEAR
    PUSH BX
    PUSH DX
    CALL SKIP_SPACES
    XOR AX,AX
GN_DIGIT:
    MOV BL,[DI]
    SUB BL,'0'
    CMP BL,9
    JA GN_DONE
    MOV DX,10
    MUL DX
    XOR BH,BH
    ADD AX,BX
    INC DI
    JMP GN_DIGIT
GN_DONE:
    POP DX
    POP BX
    RET
GET_NUM ENDP

; AX = low word of the BIOS timer tick count.
GET_TICKS PROC NEAR
    PUSH ES
    MOV AX,40H
    MOV ES,AX
    MOV AX,ES:[6CH]
    POP ES
    RET
GET_TICKS ENDP

; CX = depth (1 or more) -> DX:AX = leaf nodes of the side to move.
PERFT PROC NEAR
    PUSH BX
    PUSH SI
    PUSH DI
    PUSH BP
    MOV AX,CX
    DEC AX
    MOV AH,AL
    XOR AL,AL                       ; (depth - 1) * 256
    ADD AX,OFFSET PERFT_BUF
    MOV DI,AX
    PUSH CX
    XOR BL,BL
    CALL GEN_LEGAL
    MOV BP,CX                       ; legal moves here
    POP CX
    CMP CX,1
    JNE PF_DEEPER
    MOV AX,BP                       ; depth 1: just count them
    XOR DX,DX
    JMP SHORT PF_DONE
PF_DEEPER:
    XOR SI,SI
    XOR BX,BX                       ; BX:SI = running total
    OR BP,BP
    JZ PF_TOTAL
PF_MOVE:
    MOV AX,[DI]
    CALL MAKE_MOVE
    DEC CX
    CALL PERFT
    INC CX
    ADD SI,AX
    ADC BX,DX
    CALL UNMAKE_MOVE
    ADD DI,2
    DEC BP
    JNZ PF_MOVE
PF_TOTAL:
    MOV AX,SI
    MOV DX,BX
PF_DONE:
    POP BP
    POP DI
    POP SI
    POP BX
    RET
PERFT ENDP

; SI -> input; copies one line (without CR/LF) to LINE.  CF = 1 at the end.
GET_LINE PROC NEAR
    PUSH AX
    PUSH CX
    PUSH DI
GL_SKIP:
    MOV AL,[SI]
    OR AL,AL
    JZ GL_EOF
    CMP AL,13
    JE GL_EOL
    CMP AL,10
    JNE GL_COPY_START
GL_EOL:
    INC SI
    JMP GL_SKIP
GL_COPY_START:
    MOV DI,OFFSET LINE
    MOV CX,127
GL_COPY:
    MOV AL,[SI]
    OR AL,AL
    JZ GL_END_LINE
    CMP AL,13
    JE GL_END_LINE
    CMP AL,10
    JE GL_END_LINE
    MOV [DI],AL
    INC DI
    INC SI
    LOOP GL_COPY
GL_END_LINE:
    MOV BYTE PTR [DI],0
    CLC
    JMP SHORT GL_DONE
GL_EOF:
    STC
GL_DONE:
    POP DI
    POP CX
    POP AX
    RET
GET_LINE ENDP

SKIP_SPACES PROC NEAR               ; DI -> text
SSP_NEXT:
    CMP BYTE PTR [DI],' '
    JNE SSP_DONE
    INC DI
    JMP SSP_NEXT
SSP_DONE:
    RET
SKIP_SPACES ENDP

PUT_CHAR PROC NEAR                  ; AL
    PUSH AX
    PUSH DX
    MOV DL,AL
    MOV AH,02H
    INT 21H
    POP DX
    POP AX
    RET
PUT_CHAR ENDP

PUT_STR PROC NEAR                   ; SI -> zero-terminated text
    PUSH AX
    PUSH SI
PST_NEXT:
    LODSB
    OR AL,AL
    JZ PST_DONE
    CALL PUT_CHAR
    JMP PST_NEXT
PST_DONE:
    POP SI
    POP AX
    RET
PUT_STR ENDP

NEWLINE PROC NEAR
    PUSH AX
    MOV AL,13
    CALL PUT_CHAR
    MOV AL,10
    CALL PUT_CHAR
    POP AX
    RET
NEWLINE ENDP

PUT_HEX2 PROC NEAR                  ; AL as two hex digits
    PUSH AX
    PUSH CX
    MOV AH,AL
    MOV CL,4
    SHR AL,CL
    CALL HEX_DIGIT
    MOV AL,AH
    AND AL,0FH
    CALL HEX_DIGIT
    POP CX
    POP AX
    RET
PUT_HEX2 ENDP

HEX_DIGIT PROC NEAR
    ADD AL,'0'
    CMP AL,'9'
    JBE HD_OUT
    ADD AL,7
HD_OUT:
    CALL PUT_CHAR
    RET
HEX_DIGIT ENDP

PUT_SQUARE PROC NEAR                ; AL = square -> e.g. h2
    PUSH AX
    PUSH BX
    XOR AH,AH
    MOV BL,16
    DIV BL
    MOV BL,AL
    MOV AL,AH
    ADD AL,'a'-2
    CALL PUT_CHAR
    MOV AL,BL
    ADD AL,'0'-2
    CALL PUT_CHAR
    POP BX
    POP AX
    RET
PUT_SQUARE ENDP

; DX:AX unsigned -> decimal
PUT_DEC32 PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    XOR CX,CX
PDD_DIVIDE:
    MOV BX,10
    MOV SI,AX                       ; divide DX:AX by 10 in two steps
    MOV AX,DX
    XOR DX,DX
    DIV BX                          ; high word
    XCHG AX,SI
    DIV BX                          ; low word with the high remainder
    PUSH DX
    INC CX
    MOV DX,SI
    MOV BX,AX
    OR BX,DX
    JNZ PDD_DIVIDE
PDD_DIGIT:
    POP AX
    ADD AL,'0'
    CALL PUT_CHAR
    LOOP PDD_DIGIT
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
PUT_DEC32 ENDP

RESSEG ENDS

STACKSEG SEGMENT PARA STACK 'STACK'
    DW 512 DUP(?)
STACKSEG ENDS
    END START
