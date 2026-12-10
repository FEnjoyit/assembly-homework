; YJPUZ.INC - endgame challenges, included in YJKEY.ASM.
;
; A level is a position with Red to move and a limit of N Red moves
; (YJPUZZLE.INC, generated and proven by tests/xqpuzzle.py).  The player
; takes Red, the computer defends Black with the advanced search.  The
; level is passed when Black is left without a legal move (checkmate or
; stalemate) within N Red moves; after the N-th Red move without it, the
; level is failed and only undo, R (retry) or the menu are left.  The
; state is worked out from the game itself (moves made, game status), so
; undo needs no extra bookkeeping.  Passed levels are bits in PZ_DONE,
; which is saved on disk with the records.
    PUBLIC PZ_LEVEL,PZ_LIMITS,PZ_NAMES,PZ_STATE,PZ_MOVES,PZ_TOTAL
    INCLUDE YJPUZZLE.INC
PZ_LEVEL    DB 1                    ; level on the board, 1..PZ_COUNT
PZ_TOTAL    DB PZ_COUNT             ; for YJMENU and YJDRAW

; The position of level PZ_LEVEL, PLY = 0.
PZ_LOAD PROC NEAR
    PUSH BX
    PUSH SI
    MOV BL,PZ_LEVEL
    XOR BH,BH
    DEC BX
    SHL BX,1
    MOV SI,PZ_FENS[BX]
    CALL LOAD_FEN
    POP SI
    POP BX
    RET
PZ_LOAD ENDP

; AX = Red moves made: Red moves at plies 0, 2, 4 ...
PZ_MOVES PROC NEAR
    MOV AX,PLY
    INC AX
    SHR AX,1
    RET
PZ_MOVES ENDP

; AL = 0 still to play (or not an endgame on the board), 1 passed,
; 2 failed.  Trial moves in the sandbox do not count.
PZ_STATE PROC NEAR
    PUSH BX
    XOR AL,AL
    CMP GAME_MODE,MODE_PUZZLE
    JNE PZS_DONE
    CMP SANDBOX,0
    JNE PZS_DONE
    MOV BL,GAME_STATE
    CMP BL,ST_BLK_LONG
    JE PZS_WON                      ; Black loses by perpetual check
    CMP BL,ST_RED_LONG
    JE PZS_FAIL
    CMP BL,ST_MATE
    JB PZS_PLAY
    CMP SIDE,0                      ; mate or stalemate: the side to
    JNE PZS_WON                     ; move has lost
    JMP SHORT PZS_FAIL
PZS_PLAY:
    CMP SIDE,0
    JE PZS_DONE                     ; Red to move: go on
    PUSH AX
    MOV BL,PZ_LEVEL
    XOR BH,BH
    MOV BL,PZ_LIMITS[BX-1]
    CALL PZ_MOVES
    CMP AX,BX
    POP AX
    JB PZS_DONE                     ; Red still has moves left
PZS_FAIL:
    MOV AL,2
    JMP SHORT PZS_DONE
PZS_WON:
    MOV AL,1
PZS_DONE:
    POP BX
    RET
PZ_STATE ENDP

; After a move or an undo in an endgame: remember a passed level (it is
; written to disk with the records) and show the level rows.
PZ_AFTER PROC NEAR
    CMP GAME_MODE,MODE_PUZZLE
    JNE PZA_RET
    CMP SANDBOX,0
    JNE PZA_RET
    PUSH AX
    PUSH BX
    PUSH CX
    CALL PZ_STATE
    CMP AL,1
    JNE PZA_DRAW
    MOV CL,PZ_LEVEL
    DEC CL
    MOV BX,1
    SHL BX,CL
    TEST PZ_DONE,BX
    JNZ PZA_DRAW
    OR PZ_DONE,BX
    MOV BOOK_DIRTY,1
PZA_DRAW:
    CALL DRAW_PZ_ROWS
    POP CX
    POP BX
    POP AX
PZA_RET:
    RET
PZ_AFTER ENDP

; R in an endgame (not in the sandbox): the level from the start.
PZ_RETRY PROC NEAR
    CALL RESET_GAME
    CALL DRAW_ALL
    MOV SI,OFFSET SND_POP
    JMP SOUND_START
PZ_RETRY ENDP
