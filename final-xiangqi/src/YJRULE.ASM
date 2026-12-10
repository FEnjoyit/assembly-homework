; YJRULE.ASM - Xiangqi rules for YIJIAN: board, FEN, move generation,
; king safety (including the flying general), make/unmake, game status
; and Chinese move notation.  Linked into the resident program and into
; the perft test driver.  Every procedure is NEAR, expects DS = RESSEG,
; and keeps all registers except the documented results.
    INCLUDE YJDEFS.INC
    INCLUDE YJGLYPH.INC

RESSEG SEGMENT PARA PUBLIC 'RES'
    ASSUME CS:RESSEG,DS:RESSEG
    PUBLIC BOARD,SQFLAGS,SIDE,KING_SQ,PLY,HIST,PIECE_GLYPH
    PUBLIC RULE_INIT,NEW_GAME,LOAD_FEN,WRITE_FEN,SQ_INDEX,SQ_SPLIT
    PUBLIC GEN_PSEUDO,GEN_LEGAL,MAKE_MOVE,UNMAKE_MOVE
    PUBLIC LONG_CHECK,IS_ATTACKED,IN_CHECK,GAME_STATUS,IS_LEGAL,MOVE_NOTE

BOARD       DB BOARD_BYTES DUP(OFFBOARD)
SQFLAGS     DB BOARD_BYTES DUP(0)
SIDE        DB 0                    ; side to move: 0 = Red, BLACK = Black
KING_SQ     DB 0,0                  ; square of the Red king, the Black king
PLY         DW 0                    ; entries used in HIST
HIST        DB MAX_PLY*3 DUP(0)     ; from, to, captured piece

GEN_BEGIN   DW 0
GEN_FWD     DW 0                    ; pawn step: +16 Red, -16 Black
GEN_SIDE    DB 0
GEN_FILTER  DB 0
GEN_PALACE  DB 0                    ; SQFLAGS bit of the own palace
GEN_HALF    DB 0                    ; SQFLAGS bit of the own half
STEP_ZONE   DB 0
NOTE_FROM   DB 0
NOTE_TO     DB 0
NOTE_FR     DB 0                    ; from rank and file
NOTE_FF     DB 0
NOTE_TR     DB 0                    ; to rank and file
NOTE_TF     DB 0
NOTE_SAME   DB 0                    ; identical pieces on the from file
NOTE_AHEAD  DB 0                    ; how many of them stand in front
NOTE_NAME   DB 0
WORK_LIST   DB 256 DUP(0)           ; move list of GAME_STATUS and IS_LEGAL

START_FEN   DB 'rnbakabnr/9/1c5c1/p1p1p1p1p/9/9/P1P1P1P1P/1C5C1/9/RNBAKABNR w',0
FEN_CHARS   DB 'KABNRCP'
PIECE_GLYPH DB 0,G_SHUAI,G_SHI_R,G_XIANG_R,G_MA,G_CHE,G_PAO,G_BING
            DB 0,G_JIANG,G_SHI_B,G_XIANG_B,G_MA,G_CHE,G_PAO,G_ZU

ORTHO_STEPS DW 1,-1,16,-16
ADV_STEPS   DW 15,-15,17,-17
ELE_STEPS   DW 34,17,30,15,-30,-15,-34,-17      ; target step, eye step
HORSE_STEPS DW 33,16,31,16,-33,-16,-31,-16      ; target step, leg step
            DW 18,1,-14,1,14,-1,-18,-1
GEN_TABLE   DW GEN_NONE,GEN_KING,GEN_ADVISOR,GEN_ELEPHANT
            DW GEN_HORSE,GEN_ROOK,GEN_CANNON,GEN_PAWN

; ------------------------------------------------------------------
; Board set-up
; ------------------------------------------------------------------

; Build SQFLAGS and an empty board surrounded by OFFBOARD bytes.
RULE_INIT PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DI
    PUSH ES
    PUSH DS
    POP ES
    CLD
    MOV DI,OFFSET BOARD
    MOV CX,BOARD_BYTES
    MOV AL,OFFBOARD
    REP STOSB
    MOV DI,OFFSET SQFLAGS
    MOV CX,BOARD_BYTES
    XOR AL,AL
    REP STOSB
    XOR CH,CH                       ; CH = rank
RI_RANK:
    XOR CL,CL                       ; CL = file
RI_FILE:
    CALL SQ_INDEX
    MOV BOARD[BX],0
    MOV AL,SQ_ON OR SQ_RHALF
    CMP CH,4
    JBE RI_PALACE
    MOV AL,SQ_ON OR SQ_BHALF
RI_PALACE:
    CMP CL,3
    JB RI_STORE
    CMP CL,5
    JA RI_STORE
    CMP CH,2
    JA RI_BLACK_PALACE
    OR AL,SQ_RPALACE
    JMP SHORT RI_STORE
RI_BLACK_PALACE:
    CMP CH,7
    JB RI_STORE
    OR AL,SQ_BPALACE
RI_STORE:
    MOV SQFLAGS[BX],AL
    INC CL
    CMP CL,9
    JB RI_FILE
    INC CH
    CMP CH,10
    JB RI_RANK
    POP ES
    POP DI
    POP CX
    POP BX
    POP AX
    RET
RULE_INIT ENDP

; CH = rank, CL = file -> BX = square
SQ_INDEX PROC NEAR
    PUSH AX
    MOV AL,CH
    ADD AL,2
    MOV AH,16
    MUL AH
    ADD AL,CL
    ADD AL,2
    MOV BX,AX
    POP AX
    RET
SQ_INDEX ENDP

; AL = square -> CH = rank, CL = file
SQ_SPLIT PROC NEAR
    PUSH AX
    XOR AH,AH
    MOV CH,16
    DIV CH                          ; AL = square / 16, AH = square mod 16
    MOV CH,AL
    SUB CH,2
    MOV CL,AH
    SUB CL,2
    POP AX
    RET
SQ_SPLIT ENDP

; Set the 90 playing squares to empty.
CLEAR_SQUARES PROC NEAR
    PUSH BX
    MOV BX,FIRST_SQ
CL_NEXT:
    CMP SQFLAGS[BX],0
    JE CL_SKIP
    MOV BOARD[BX],0
CL_SKIP:
    INC BX
    CMP BX,END_SQ
    JB CL_NEXT
    POP BX
    RET
CLEAR_SQUARES ENDP

; The standard opening position, Red to move.
NEW_GAME PROC NEAR
    PUSH SI
    MOV SI,OFFSET START_FEN
    CALL LOAD_FEN
    POP SI
    RET
NEW_GAME ENDP

; SI -> zero-terminated FEN (board, space, w/r or b).  CF = 1 when the
; text is not a usable setup: bad rows, unknown letters, or not exactly
; one king per side.  PLY is reset; the side to move comes from the FEN.
LOAD_FEN PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    CALL CLEAR_SQUARES
    MOV CH,9                        ; FEN starts with Black's back rank
    XOR CL,CL
    XOR DX,DX                       ; DL = Red kings, DH = Black kings
LF_NEXT:
    LODSB
    CMP AL,' '
    JE LF_BOARD_END
    OR AL,AL
    JZ LF_BAD_1
    CMP AL,'/'
    JNE LF_DIGIT
    CMP CL,9
    JNE LF_BAD_1
    OR CH,CH
    JZ LF_BAD_1
    DEC CH
    XOR CL,CL
    JMP LF_NEXT
LF_BAD_1:
    JMP LF_BAD
LF_DIGIT:
    CMP AL,'1'
    JB LF_PIECE
    CMP AL,'9'
    JA LF_PIECE
    SUB AL,'0'
    ADD CL,AL
    CMP CL,9
    JA LF_BAD_1
    JMP LF_NEXT
LF_PIECE:
    CMP CL,9
    JAE LF_BAD_1
    CALL FEN_PIECE                  ; AL = piece code, 0 if unknown
    OR AL,AL
    JZ LF_BAD_1
    CALL SQ_INDEX
    MOV BOARD[BX],AL
    MOV AH,AL
    AND AH,7
    CMP AH,P_KING
    JNE LF_PLACED
    TEST AL,BLACK
    JNZ LF_BLACK_KING
    INC DL
    MOV KING_SQ,BL
    JMP SHORT LF_PLACED
LF_BLACK_KING:
    INC DH
    MOV KING_SQ+1,BL
LF_PLACED:
    INC CL
    JMP LF_NEXT
LF_BOARD_END:
    OR CH,CH
    JNZ LF_BAD
    CMP CL,9
    JNE LF_BAD
    CMP DX,0101H
    JNE LF_BAD
LF_SPACES:
    LODSB
    CMP AL,' '
    JE LF_SPACES
    MOV AH,0
    CMP AL,'w'
    JE LF_SIDE
    CMP AL,'r'
    JE LF_SIDE
    MOV AH,BLACK
    CMP AL,'b'
    JNE LF_BAD
LF_SIDE:
    MOV SIDE,AH
    MOV PLY,0
    CLC
    JMP SHORT LF_DONE
LF_BAD:
    STC
LF_DONE:
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
LOAD_FEN ENDP

; AL = FEN letter -> AL = piece code (0 if unknown).  AH is changed.
; Upper case is Red, lower case Black; H/E are accepted for N/B.
FEN_PIECE PROC NEAR
    PUSH BX
    PUSH CX
    MOV AH,0
    CMP AL,'a'
    JB FP_UPPER
    SUB AL,20H
    MOV AH,BLACK
FP_UPPER:
    CMP AL,'H'
    JNE FP_NOT_H
    MOV AL,'N'
FP_NOT_H:
    CMP AL,'E'
    JNE FP_LOOK
    MOV AL,'B'
FP_LOOK:
    MOV BX,OFFSET FEN_CHARS
    MOV CL,1
FP_SCAN:
    CMP AL,[BX]
    JE FP_FOUND
    INC BX
    INC CL
    CMP CL,8
    JB FP_SCAN
    XOR AL,AL
    JMP SHORT FP_DONE
FP_FOUND:
    MOV AL,CL
    OR AL,AH
FP_DONE:
    POP CX
    POP BX
    RET
FEN_PIECE ENDP

; ES:DI -> buffer.  Writes the position as FEN and a zero byte; DI is
; left on the zero byte.
WRITE_FEN PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    MOV CH,9
WF_RANK:
    XOR CL,CL
    XOR DL,DL                       ; empty squares not yet written
WF_FILE:
    CALL SQ_INDEX
    MOV AL,BOARD[BX]
    OR AL,AL
    JNZ WF_PIECE
    INC DL
    JMP SHORT WF_STEP
WF_PIECE:
    CALL WF_FLUSH
    MOV AH,AL
    AND AL,7
    MOV BL,AL
    XOR BH,BH
    MOV AL,FEN_CHARS[BX-1]
    TEST AH,BLACK
    JZ WF_PUT
    ADD AL,20H
WF_PUT:
    STOSB
WF_STEP:
    INC CL
    CMP CL,9
    JB WF_FILE
    CALL WF_FLUSH
    OR CH,CH
    JZ WF_SIDE
    MOV AL,'/'
    STOSB
    DEC CH
    JMP WF_RANK
WF_SIDE:
    MOV AL,' '
    STOSB
    MOV AL,'w'
    CMP SIDE,0
    JE WF_LETTER
    MOV AL,'b'
WF_LETTER:
    STOSB
    MOV BYTE PTR ES:[DI],0
    POP DX
    POP CX
    POP BX
    POP AX
    RET
WRITE_FEN ENDP

WF_FLUSH PROC NEAR                  ; write the pending run of empties (DL)
    OR DL,DL
    JZ WFF_DONE
    PUSH AX
    MOV AL,DL
    ADD AL,'0'
    STOSB
    POP AX
    XOR DL,DL
WFF_DONE:
    RET
WF_FLUSH ENDP

; ------------------------------------------------------------------
; Move generation
; ------------------------------------------------------------------

; Pseudo-legal moves of the side to move (own king safety not checked).
; In:  DI -> list buffer, BL = only moves from this square (0 = all).
; Out: CX = number of moves; the buffer holds CX pairs (from, to).
GEN_PSEUDO PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV GEN_BEGIN,DI
    MOV GEN_FILTER,BL
    MOV AL,SIDE
    MOV GEN_SIDE,AL
    MOV GEN_PALACE,SQ_RPALACE
    MOV GEN_HALF,SQ_RHALF
    MOV GEN_FWD,16
    OR AL,AL
    JZ GP_READY
    MOV GEN_PALACE,SQ_BPALACE
    MOV GEN_HALF,SQ_BHALF
    MOV GEN_FWD,-16
GP_READY:
    MOV SI,FIRST_SQ
GP_SQUARE:
    MOV AL,GEN_FILTER
    OR AL,AL
    JZ GP_ANY
    MOV BX,SI
    CMP BL,AL
    JNE GP_NEXT
GP_ANY:
    MOV AL,BOARD[SI]
    OR AL,AL
    JZ GP_NEXT
    CMP AL,OFFBOARD
    JE GP_NEXT
    MOV AH,AL
    AND AH,BLACK
    CMP AH,GEN_SIDE
    JNE GP_NEXT
    AND AX,7
    MOV BX,AX
    SHL BX,1
    CALL GEN_TABLE[BX]              ; generators use SI = from, DI = list
GP_NEXT:
    INC SI
    CMP SI,END_SQ
    JB GP_SQUARE
    MOV CX,DI
    SUB CX,GEN_BEGIN
    SHR CX,1
    POP DI
    POP SI
    POP DX
    POP BX
    POP AX
    RET
GEN_PSEUDO ENDP

; DX = target, SI = from, DI = list pointer.  Adds the move when the
; target is empty or holds an enemy piece.  Returns AL = the target's
; contents (OFFBOARD, 0 or a piece), so sliders know when to stop.
TRY_TO PROC NEAR
    PUSH BX
    MOV BX,DX
    MOV AL,BOARD[BX]
    CMP AL,OFFBOARD
    JE TT_DONE
    OR AL,AL
    JZ TT_ADD
    MOV AH,AL
    AND AH,BLACK
    CMP AH,GEN_SIDE
    JE TT_DONE                      ; own piece
TT_ADD:
    MOV BX,SI
    MOV [DI],BL
    MOV [DI+1],DL
    ADD DI,2
TT_DONE:
    POP BX
    RET
TRY_TO ENDP

GEN_NONE PROC NEAR
    RET
GEN_NONE ENDP

GEN_KING PROC NEAR                  ; one orthogonal step inside the palace
    MOV BX,OFFSET ORTHO_STEPS
    CALL PALACE_STEPS
    RET
GEN_KING ENDP

GEN_ADVISOR PROC NEAR               ; one diagonal step inside the palace
    MOV BX,OFFSET ADV_STEPS
    CALL PALACE_STEPS
    RET
GEN_ADVISOR ENDP

; BX -> four steps; each target must lie in the own palace.
PALACE_STEPS PROC NEAR
    MOV CX,4
PS_NEXT:
    MOV DX,SI
    ADD DX,[BX]
    PUSH BX
    MOV BX,DX
    MOV AL,SQFLAGS[BX]
    POP BX
    MOV AH,GEN_PALACE
    TEST AL,AH
    JZ PS_SKIP
    CALL TRY_TO
PS_SKIP:
    ADD BX,2
    LOOP PS_NEXT
    RET
PALACE_STEPS ENDP

GEN_ELEPHANT PROC NEAR              ; two diagonal steps, eye empty, own half
    MOV AL,GEN_HALF
    MOV STEP_ZONE,AL
    MOV BX,OFFSET ELE_STEPS
    MOV CX,4
    CALL BLOCKED_STEPS
    RET
GEN_ELEPHANT ENDP

GEN_HORSE PROC NEAR                 ; L-shaped jump, leg square empty
    MOV STEP_ZONE,SQ_ON
    MOV BX,OFFSET HORSE_STEPS
    MOV CX,8
    CALL BLOCKED_STEPS
    RET
GEN_HORSE ENDP

; BX -> CX pairs (target step, blocking step).  The target is added when
; it lies in STEP_ZONE and the blocking square is empty.
BLOCKED_STEPS PROC NEAR
BS_NEXT:
    MOV DX,SI
    ADD DX,[BX]
    PUSH BX
    MOV BX,DX
    MOV AL,SQFLAGS[BX]
    POP BX
    MOV AH,STEP_ZONE
    TEST AL,AH
    JZ BS_SKIP
    PUSH BX
    MOV AX,SI
    ADD AX,[BX+2]
    MOV BX,AX
    MOV AL,BOARD[BX]                ; horse leg or elephant eye
    POP BX
    OR AL,AL
    JNZ BS_SKIP
    CALL TRY_TO
BS_SKIP:
    ADD BX,4
    LOOP BS_NEXT
    RET
BLOCKED_STEPS ENDP

GEN_ROOK PROC NEAR                  ; slide until the first piece
    MOV BX,OFFSET ORTHO_STEPS
    MOV CX,4
GR_DIRECTION:
    MOV DX,SI
GR_STEP:
    ADD DX,[BX]
    CALL TRY_TO
    OR AL,AL
    JZ GR_STEP                      ; empty: keep sliding
    ADD BX,2
    LOOP GR_DIRECTION
    RET
GEN_ROOK ENDP

; Moves like a rook without capturing; captures by jumping over exactly
; one piece (the screen).
GEN_CANNON PROC NEAR
    MOV BX,OFFSET ORTHO_STEPS
    MOV CX,4
GC_DIRECTION:
    MOV DX,SI
GC_QUIET:
    ADD DX,[BX]
    PUSH BX
    MOV BX,DX
    MOV AL,BOARD[BX]
    POP BX
    CMP AL,OFFBOARD
    JE GC_END
    OR AL,AL
    JNZ GC_SCREEN
    CALL TRY_TO
    JMP GC_QUIET
GC_SCREEN:
    ADD DX,[BX]
    PUSH BX
    MOV BX,DX
    MOV AL,BOARD[BX]
    POP BX
    CMP AL,OFFBOARD
    JE GC_END
    OR AL,AL
    JZ GC_SCREEN
    MOV AH,AL
    AND AH,BLACK
    CMP AH,GEN_SIDE
    JE GC_END
    CALL TRY_TO                     ; enemy behind the screen
GC_END:
    ADD BX,2
    LOOP GC_DIRECTION
    RET
GEN_CANNON ENDP

; Forward one step; after crossing the river also one step sideways.
GEN_PAWN PROC NEAR
    MOV DX,SI
    ADD DX,GEN_FWD
    CALL TRY_TO
    MOV AL,SQFLAGS[SI]
    MOV AH,GEN_HALF
    TEST AL,AH
    JNZ GPW_DONE                    ; still on the own side of the river
    MOV DX,SI
    INC DX
    CALL TRY_TO
    MOV DX,SI
    DEC DX
    CALL TRY_TO
GPW_DONE:
    RET
GEN_PAWN ENDP

; Legal moves: the pseudo-legal ones that do not leave the own king
; attacked or facing the other king.  Same interface as GEN_PSEUDO.
GEN_LEGAL PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    MOV BP,DI
    CALL GEN_PSEUDO
    MOV SI,BP                       ; read pointer
    MOV DI,BP                       ; write pointer
    JCXZ GL_DONE
GL_NEXT:
    MOV AX,[SI]
    CALL MAKE_MOVE
    JC GL_DROP
    MOV DL,SIDE
    XOR DL,BLACK                    ; the side that has just moved
    CALL IN_CHECK
    PUSHF
    CALL UNMAKE_MOVE
    POPF
    JC GL_DROP
    MOV AX,[SI]
    MOV [DI],AX
    ADD DI,2
GL_DROP:
    ADD SI,2
    LOOP GL_NEXT
GL_DONE:
    MOV CX,DI
    SUB CX,BP
    SHR CX,1
    POP BP
    POP DI
    POP SI
    POP DX
    POP BX
    POP AX
    RET
GEN_LEGAL ENDP

; ------------------------------------------------------------------
; Making moves
; ------------------------------------------------------------------

; AL = from, AH = to.  Moves the piece, records the move in HIST and
; passes the turn.  CF = 1 (and nothing changes) when HIST is full.
MAKE_MOVE PROC NEAR
    PUSH BX
    PUSH CX
    PUSH DI
    MOV DI,PLY
    CMP DI,MAX_PLY
    JB MM_ROOM
    STC
    JMP SHORT MM_DONE
MM_ROOM:
    MOV CX,DI
    SHL DI,1
    ADD DI,CX                       ; DI = PLY * 3
    ADD DI,OFFSET HIST
    MOV [DI],AL
    MOV [DI+1],AH
    XOR BH,BH
    MOV BL,AH
    MOV CL,BOARD[BX]                ; captured piece (or 0)
    MOV [DI+2],CL
    MOV BL,AL
    MOV CH,BOARD[BX]                ; moving piece
    MOV BOARD[BX],0
    MOV BL,AH
    MOV BOARD[BX],CH
    MOV CL,CH
    AND CL,7
    CMP CL,P_KING
    JNE MM_TURN
    MOV BL,CH
    MOV CL,3
    SHR BL,CL                       ; 0 = Red king, 1 = Black king
    MOV KING_SQ[BX],AH
MM_TURN:
    XOR SIDE,BLACK
    INC PLY
    CLC
MM_DONE:
    POP DI
    POP CX
    POP BX
    RET
MAKE_MOVE ENDP

; Takes back the last move.  Out: AL = from, AH = to.  CF = 1 if there
; is no move to take back.
UNMAKE_MOVE PROC NEAR
    PUSH BX
    PUSH CX
    PUSH DI
    MOV DI,PLY
    OR DI,DI
    JNZ UM_HAVE
    STC
    JMP SHORT UM_DONE
UM_HAVE:
    DEC DI
    MOV PLY,DI
    MOV CX,DI
    SHL DI,1
    ADD DI,CX
    ADD DI,OFFSET HIST
    MOV AL,[DI]
    MOV AH,[DI+1]
    XOR BH,BH
    MOV BL,AH
    MOV CH,BOARD[BX]                ; the piece that moved
    MOV CL,[DI+2]
    MOV BOARD[BX],CL                ; captured piece comes back
    MOV BL,AL
    MOV BOARD[BX],CH
    MOV CL,CH
    AND CL,7
    CMP CL,P_KING
    JNE UM_TURN
    MOV BL,CH
    MOV CL,3
    SHR BL,CL
    MOV KING_SQ[BX],AL
UM_TURN:
    XOR SIDE,BLACK
    CLC
UM_DONE:
    POP DI
    POP CX
    POP BX
    RET
UNMAKE_MOVE ENDP

; ------------------------------------------------------------------
; Attacks and game state
; ------------------------------------------------------------------

; BL = square, DL = side that owns it (0 or BLACK).  CF = 1 when the
; other side attacks it with a rook, cannon, horse or pawn, or when the
; other king stands on the same file with nothing between (flying general).
IS_ATTACKED PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    XOR BH,BH
    MOV SI,BX                       ; SI = square under attack
    MOV DH,DL
    XOR DH,BLACK                    ; DH = attacking side
    MOV BX,OFFSET ORTHO_STEPS
    MOV CX,4
IA_LINE:
    MOV BP,[BX]
    MOV DI,SI
    XOR AH,AH                       ; pieces passed on this line
IA_WALK:
    ADD DI,BP
    MOV AL,BOARD[DI]
    CMP AL,OFFBOARD
    JE IA_LINE_END
    OR AL,AL
    JZ IA_WALK
    MOV DL,AL
    AND DL,BLACK
    CMP DL,DH
    JNE IA_PASS                     ; own piece: only a screen
    AND AL,7
    OR AH,AH
    JNZ IA_SECOND
    CMP AL,P_ROOK
    JE IA_HIT_1
    CMP AL,P_KING
    JNE IA_PASS
    CMP BP,16
    JE IA_HIT_1
    CMP BP,-16
    JE IA_HIT_1
    JMP SHORT IA_PASS
IA_SECOND:
    CMP AL,P_CANNON
    JE IA_HIT_1
    JMP SHORT IA_LINE_END
IA_PASS:
    INC AH
    CMP AH,2
    JB IA_WALK
IA_LINE_END:
    ADD BX,2
    LOOP IA_LINE
    JMP SHORT IA_HORSES
IA_HIT_1:
    JMP IA_HIT
IA_HORSES:
    MOV BX,OFFSET HORSE_STEPS
    MOV CX,8
    MOV AL,DH
    OR AL,P_HORSE
IA_HORSE:
    MOV DI,SI
    SUB DI,[BX]                     ; where a horse would jump from
    CMP BOARD[DI],AL
    JNE IA_HORSE_NEXT
    ADD DI,[BX+2]                   ; that horse's leg
    CMP BOARD[DI],0
    JE IA_HIT
IA_HORSE_NEXT:
    ADD BX,4
    LOOP IA_HORSE
    MOV AL,DH
    OR AL,P_PAWN
    MOV DI,SI
    SUB DI,16                       ; a Red pawn attacks from below
    OR DH,DH
    JZ IA_PAWN_FRONT
    ADD DI,32                       ; a Black pawn attacks from above
IA_PAWN_FRONT:
    CMP BOARD[DI],AL
    JE IA_HIT
    ; A pawn beside the square can step onto it only after crossing the
    ; river, that is when the square lies on the defender's half.
    MOV DL,SQ_RHALF
    OR DH,DH
    JNZ IA_HALF
    MOV DL,SQ_BHALF
IA_HALF:
    MOV AH,SQFLAGS[SI]
    TEST AH,DL
    JZ IA_NO
    CMP BOARD[SI+1],AL
    JE IA_HIT
    CMP BOARD[SI-1],AL
    JE IA_HIT
IA_NO:
    CLC
    JMP SHORT IA_DONE
IA_HIT:
    STC
IA_DONE:
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
IS_ATTACKED ENDP

; DL = side (0 or BLACK) -> CF = 1 if that side's king is attacked.
IN_CHECK PROC NEAR
    PUSH BX
    PUSH CX
    XOR BH,BH
    MOV BL,DL
    MOV CL,3
    SHR BL,CL
    MOV BL,KING_SQ[BX]
    CALL IS_ATTACKED
    POP CX
    POP BX
    RET
IN_CHECK ENDP

; AL = 0 or the side losing by unilateral perpetual check.
; Compare three cycles of even length, from 4 plies up to PLY/3.
; The first non-capturing move may enter from a different square.
; Only on a match, undo and replay the moves to verify every check.
; UNMAKE_MOVE leaves HIST intact. No board copies or hashes are needed.
LONG_CHECK PROC NEAR
    XOR AX,AX
    CMP PLY,12
    JAE LC_BEGIN
    RET
LC_BEGIN:
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH ES
    PUSH DS
    POP ES
    CLD
    MOV DX,PLY
    MOV BX,DX
    SHL DX,1
    ADD DX,BX
    ADD DX,OFFSET HIST              ; end of played history
    MOV BP,12                       ; cycle length in bytes
LC_TRY:
    MOV BX,DX
    SUB BX,BP
    SUB BX,BP
    SUB BX,BP
    CMP BX,OFFSET HIST
    JB LC_NONE
    MOV SI,BX
    INC SI                          ; skip only the first source square
    MOV DI,SI
    ADD DI,BP
    MOV CX,BP
    SHL CX,1
    DEC CX
    REPE CMPSB
    JNE LC_NEXT
    MOV SI,BX
LC_QUIET:
    CMP BYTE PTR [SI+2],0
    JNE LC_NONE                     ; no cycle can include a capture
    ADD SI,3
    CMP SI,DX
    JB LC_QUIET
    MOV DI,DX
    MOV SI,DI
LC_BACK:
    CALL UNMAKE_MOVE
    SUB SI,3
    CMP SI,BX
    JA LC_BACK
    MOV CX,0101H                    ; CH = Red always checks, CL = Black
LC_PLAY:
    MOV AX,[SI]
    CALL MAKE_MOVE
    MOV DL,SIDE
    CALL IN_CHECK
    JC LC_STEP
    CMP SIDE,BLACK
    JE LC_RED
    XOR CL,CL
    JMP SHORT LC_STEP
LC_RED:
    XOR CH,CH
LC_STEP:
    ADD SI,3
    CMP SI,DI
    JB LC_PLAY
    CMP CH,CL
    JE LC_NONE                      ; neither or both: no unilateral loss
    MOV AL,ST_RED_LONG
    JA LC_DONE
    MOV AL,ST_BLK_LONG
    JMP SHORT LC_DONE
LC_NEXT:
    ADD BP,6
    JMP LC_TRY
LC_NONE:
    XOR AL,AL
LC_DONE:
    POP ES
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    RET
LONG_CHECK ENDP

; Mate and stalemate take precedence over a repetition claim.
GAME_STATUS PROC NEAR
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI
    MOV DI,OFFSET WORK_LIST
    XOR BL,BL
    CALL GEN_LEGAL
    MOV DL,SIDE
    CALL IN_CHECK
    JNC GS_FREE
    MOV AL,ST_CHECK
    OR CX,CX
    JNZ GS_DONE
    MOV AL,ST_MATE
    JMP SHORT GS_DONE
GS_FREE:
    MOV AL,ST_PLAY
    OR CX,CX
    JNZ GS_DONE
    MOV AL,ST_STALE
GS_DONE:
    CMP AL,ST_MATE
    JAE GS_OUT
    MOV BL,AL
    CALL LONG_CHECK
    OR AL,AL
    JNZ GS_OUT
    MOV AL,BL
GS_OUT:
    POP DI
    POP DX
    POP CX
    POP BX
    RET
GAME_STATUS ENDP

; AL = from, AH = to -> CF = 0 if the move is legal for the side to move.
IS_LEGAL PROC NEAR
    PUSH BX
    PUSH CX
    PUSH DI
    MOV DI,OFFSET WORK_LIST
    MOV BL,AL
    CALL GEN_LEGAL
    JCXZ IL_NO
IL_SCAN:
    CMP AH,[DI+1]
    JE IL_YES
    ADD DI,2
    LOOP IL_SCAN
IL_NO:
    STC
    JMP SHORT IL_DONE
IL_YES:
    CLC
IL_DONE:
    POP DI
    POP CX
    POP BX
    RET
IS_LEGAL ENDP

; ------------------------------------------------------------------
; Chinese notation, e.g. PAO-ER-PING-WU (pao er ping wu) or MA 8 JIN 7
; ------------------------------------------------------------------

; AL = from, AH = to, on the board before the move; DI -> output (DS).
; Writes a text string (glyph tags and ASCII digits) and a zero byte.
; Red files and distances use Chinese numerals, Black uses digits.
; Two or more identical pieces on one file are told apart by
; qian/zhong/hou (front/middle/back) or ordinals.
MOVE_NOTE PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI
    MOV NOTE_FROM,AL
    MOV NOTE_TO,AH
    CALL SQ_SPLIT
    MOV NOTE_FR,CH
    MOV NOTE_FF,CL
    MOV AL,AH
    CALL SQ_SPLIT
    MOV NOTE_TR,CH
    MOV NOTE_TF,CL
    XOR BH,BH
    MOV BL,NOTE_FROM
    MOV DL,BOARD[BX]                ; DL = moving piece
    MOV DH,DL
    AND DH,BLACK                    ; DH = its side
    MOV NOTE_SAME,0
    MOV NOTE_AHEAD,0
    XOR CH,CH
    MOV CL,NOTE_FF
MN_SCAN:
    CALL SQ_INDEX
    CMP BOARD[BX],DL
    JNE MN_SCAN_NEXT
    INC NOTE_SAME
    CMP CH,NOTE_FR
    JE MN_SCAN_NEXT
    JA MN_HIGHER
    OR DH,DH                        ; lower rank: in front for Black
    JZ MN_SCAN_NEXT
    INC NOTE_AHEAD
    JMP SHORT MN_SCAN_NEXT
MN_HIGHER:
    OR DH,DH                        ; higher rank: in front for Red
    JNZ MN_SCAN_NEXT
    INC NOTE_AHEAD
MN_SCAN_NEXT:
    INC CH
    CMP CH,10
    JB MN_SCAN
    MOV BL,DL
    XOR BH,BH
    MOV AL,PIECE_GLYPH[BX]
    OR AL,GLYPH_TAG
    MOV NOTE_NAME,AL
    CMP NOTE_SAME,2
    JB MN_PLAIN
    CALL NOTE_TAG
    MOV AL,NOTE_NAME
    MOV [DI],AL
    INC DI
    JMP SHORT MN_ACTION
MN_PLAIN:
    MOV AL,NOTE_NAME
    MOV [DI],AL
    INC DI
    MOV AL,NOTE_FF
    CALL FILE_NUMBER
    CALL PUT_NUMBER
MN_ACTION:
    MOV AL,NOTE_TR
    CMP AL,NOTE_FR
    JNE MN_VERTICAL
    MOV BYTE PTR [DI],GLYPH_TAG+G_PING
    INC DI
    MOV AL,NOTE_TF
    CALL FILE_NUMBER
    CALL PUT_NUMBER
    JMP SHORT MN_END
MN_VERTICAL:
    MOV AH,GLYPH_TAG+G_JIN
    SUB AL,NOTE_FR                  ; AL = rank change, signed
    OR DH,DH
    JZ MN_DIRECTION
    NEG AL                          ; Black advances towards rank 0
MN_DIRECTION:
    OR AL,AL
    JG MN_FORWARD
    MOV AH,GLYPH_TAG+G_TUI
    NEG AL
MN_FORWARD:
    MOV [DI],AH
    INC DI
    MOV CL,DL
    AND CL,7
    CMP CL,P_HORSE
    JE MN_TO_FILE
    CMP CL,P_ADVISOR
    JE MN_TO_FILE
    CMP CL,P_ELEPHANT
    JE MN_TO_FILE
    CALL PUT_NUMBER                 ; straight movers give the distance
    JMP SHORT MN_END
MN_TO_FILE:
    MOV AL,NOTE_TF                  ; diagonal movers give the target file
    CALL FILE_NUMBER
    CALL PUT_NUMBER
MN_END:
    MOV BYTE PTR [DI],0
    POP DI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
MOVE_NOTE ENDP

; Front / middle / back (or an ordinal) for the moving piece; DI advances.
NOTE_TAG PROC NEAR
    PUSH AX
    PUSH BX
    MOV AL,NOTE_AHEAD
    MOV AH,NOTE_SAME
    MOV BL,GLYPH_TAG+G_QIAN
    OR AL,AL
    JZ NT_PUT
    MOV BL,GLYPH_TAG+G_HOU
    INC AL                          ; AL = position counted from the front
    CMP AL,AH
    JE NT_PUT
    MOV BL,GLYPH_TAG+G_ZHONG
    CMP AH,3
    JE NT_PUT
    MOV BL,GLYPH_TAG+G_N1-1
    ADD BL,AL
NT_PUT:
    MOV [DI],BL
    INC DI
    POP BX
    POP AX
    RET
NOTE_TAG ENDP

; AL = file 0-8 -> AL = file number 1-9 as the side DH counts it
; (each side counts from its own right-hand edge).
FILE_NUMBER PROC NEAR
    OR DH,DH
    JNZ FN_BLACK
    NEG AL
    ADD AL,9
    RET
FN_BLACK:
    INC AL
    RET
FILE_NUMBER ENDP

; AL = 1-9 -> one character at DI: a Chinese numeral for Red (DH = 0),
; an ASCII digit for Black.  DI advances.
PUT_NUMBER PROC NEAR
    PUSH AX
    OR DH,DH
    JNZ PN_DIGIT
    ADD AL,GLYPH_TAG+G_N1-1
    JMP SHORT PN_STORE
PN_DIGIT:
    ADD AL,'0'
PN_STORE:
    MOV [DI],AL
    INC DI
    POP AX
    RET
PUT_NUMBER ENDP

RESSEG ENDS
    END
