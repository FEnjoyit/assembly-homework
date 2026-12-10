; YJMOUSE.ASM - mouse support for YIJIAN through the INT 33H mouse driver.
;
; While the board is shown, the driver calls MOUSE_EVENT whenever the
; pointer moves or a button goes down:
;   - the bracket cursor follows the pointer over the board;
;   - a left click on a board point does what Enter does there (select a
;     piece, move it to a marked target, drop the selection);
;   - a left click on a panel button does what its key does (U, M, T, Esc,
;     F12), and the button under the pointer is drawn lighter;
;   - the right button cancels a selection, like Esc.
; On the menu screens the events go to MENU_MOUSE (YJMENU.ASM).
; The mouse is only borrowed: the foreground program's driver state (its
; event handler, pointer position, range, visibility ...) is saved before
; the board appears and restored after it is gone.  Without a driver the
; board simply works from the keyboard alone.
    INCLUDE YJDEFS.INC

EV_MASK     EQU EV_MOVE OR EV_LEFT OR EV_RIGHT
MSTATE_MAX  EQU 640                 ; DOSBox-X needs 576 bytes

RESSEG SEGMENT PARA PUBLIC 'RES'
    ASSUME CS:RESSEG,DS:RESSEG
    EXTRN VISIBLE:BYTE,BUSY:BYTE,CUR_SQ:BYTE,STACK_TOP:WORD,SCREEN:BYTE
    EXTRN KEY_ACTION:NEAR,BOARD_HIDE:NEAR,SQ_INDEX:NEAR,MENU_MOUSE:NEAR
    EXTRN CURSOR_HIDE:NEAR,CURSOR_SHOW:NEAR,DRAW_BUTTON:NEAR,BUTTONS:WORD
    PUBLIC MOUSE_EVENT,MOUSE_SAVE,MOUSE_ATTACH,MOUSE_DETACH,MOUSE_RESTORE
    PUBLIC MOUSE_HIDE,MOUSE_SHOW,MOUSE_OK,MOUSE_ON,HOVER_BTN
    PUBLIC POINT_X,POINT_Y

MOUSE_OK    DB 0                    ; a driver answered when the board came up
MOUSE_ON    DB 0                    ; our handler is installed, pointer shown
MSTATE_OK   DB 0                    ; MSTATE holds the saved driver state
HOVER_BTN   DB 0                    ; panel button under the pointer, 0 = none
POINT_X     DW 0                    ; pointer position in pixels
POINT_Y     DW 0
OLD_MASK    DW 0                    ; the foreground program's event handler
OLD_HANDLER DD 0
SAVE_SSM    DW 0
SAVE_SPM    DW 0
    EXTRN GAME_MODE:BYTE,SANDBOX:BYTE
RP_KEYS     DB K_LEFT,K_RIGHT,K_T,K_SPACE,K_ESC
BTN_KEY     DB K_U,K_M,K_T,K_ESC,0  ; key behind each button; 0 = hide board
MSTATE      DB MSTATE_MAX DUP(0)

; ------------------------------------------------------------------
; Event handler, called by the driver with a far call:
; AX = event bits, BX = buttons, CX = x (0-639 in mode 13H), DX = y.
; ------------------------------------------------------------------

MOUSE_EVENT PROC FAR
    PUSHF
    CLI                             ; keyboard and timer wait until we are done
    CMP CS:BUSY,0
    JNE ME_SKIP                     ; never inside another handler of ours
    MOV CS:BUSY,1
    MOV CS:SAVE_SSM,SS
    MOV CS:SAVE_SPM,SP
    PUSH CS
    POP SS
    MOV SP,OFFSET STACK_TOP
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    PUSH DS
    PUSH ES
    PUSH CS
    POP DS
    CLD
    CALL MOUSE_DO
    POP ES
    POP DS
    POP BP
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    MOV SS,CS:SAVE_SSM
    MOV SP,CS:SAVE_SPM
    MOV CS:BUSY,0
ME_SKIP:
    POPF
    RET
MOUSE_EVENT ENDP

; AX = event bits, CX = x in driver units, DX = y.  DS = CS.
MOUSE_DO PROC NEAR
    CMP VISIBLE,0
    JNE MD_VISIBLE
    RET
MD_VISIBLE:
    MOV BP,AX
    SHR CX,1                        ; mode 13H: the driver counts x twice over
    MOV POINT_X,CX
    MOV POINT_Y,DX
    CMP SCREEN,SCR_GAME
    JE MD_BOARD
    JMP MENU_MOUSE                  ; a menu screen is up
MD_BOARD:
    CALL POINT_TARGET               ; BL = board point, AL = button
    TEST BP,EV_LEFT OR EV_RIGHT
    JNZ MD_DRAW
    CMP AL,HOVER_BTN                ; a plain move: anything to redraw?
    JNE MD_DRAW
    CMP BL,NO_SQ
    JE MD_RET
    CMP BL,CUR_SQ
    JE MD_RET
MD_DRAW:
    CALL MOUSE_HIDE
    CALL CURSOR_HIDE
    CALL SET_HOVER
    CMP BL,NO_SQ
    JE MD_LEFT
    MOV CUR_SQ,BL                   ; the bracket follows the pointer
MD_LEFT:
    TEST BP,EV_LEFT
    JZ MD_RIGHT
    CMP BL,NO_SQ
    JE MD_BUTTON
    MOV AL,K_ENTER                  ; click on the board = Enter on that point
    CALL KEY_ACTION
    JMP SHORT MD_SHOW
MD_BUTTON:
    OR AL,AL
    JZ MD_SHOW                      ; panel background
    MOV BL,AL
    XOR BH,BH
    CMP GAME_MODE,MODE_REPLAY
    JNE MD_LIVE
    CMP SANDBOX,0
    JNE MD_LIVE
    MOV AL,RP_KEYS[BX-1]
    JMP SHORT MD_KEY
MD_LIVE:
    MOV AL,BTN_KEY[BX-1]
    OR AL,AL
    JNZ MD_KEY
    JMP BOARD_HIDE                  ; the hide button: board, pointer and
MD_KEY:                             ; our handler all go away
    CALL KEY_ACTION
    JMP SHORT MD_SHOW
MD_RIGHT:
    TEST BP,EV_RIGHT
    JZ MD_SHOW
    MOV AL,K_ESC
    CALL KEY_ACTION
MD_SHOW:
    CALL CURSOR_SHOW
    CALL MOUSE_SHOW
MD_RET:
    RET
MOUSE_DO ENDP

; POINT_X, POINT_Y -> BL = board point under the pointer (NO_SQ on the
; panel), AL = panel button 1..BTN_COUNT (0 = none).
; Point (file f, rank r) sits at x = 20 + 20f, y = 190 - 20r and owns the
; 20 x 20 pixels around it; the outer pixels go to the nearest edge point.
POINT_TARGET PROC NEAR
    PUSH CX
    PUSH DX
    PUSH SI
    MOV BL,NO_SQ
    MOV AX,POINT_X
    CMP AX,200
    JAE PT_PANEL
    SUB AX,10
    JNC PT_FILE
    XOR AX,AX
PT_FILE:
    MOV CL,20
    DIV CL
    CMP AL,8
    JBE PT_FILE_OK
    MOV AL,8
PT_FILE_OK:
    MOV DL,AL
    MOV CX,POINT_Y
    CMP CX,199
    JBE PT_Y_OK
    MOV CX,199
PT_Y_OK:
    MOV AX,200
    SUB AX,CX                       ; 1 .. 200
    MOV CL,20
    DIV CL
    CMP AL,9
    JBE PT_RANK_OK
    MOV AL,9
PT_RANK_OK:
    MOV CH,AL
    MOV CL,DL
    CALL SQ_INDEX                   ; BX = square
    XOR AL,AL
    JMP SHORT PT_DONE
PT_PANEL:
    MOV SI,OFFSET BUTTONS           ; x0, y0, x1, y1, ... 16 bytes each
    MOV AL,1
PT_BUTTON:
    MOV CX,POINT_X
    CMP CX,[SI]
    JB PT_NEXT
    CMP CX,[SI+4]
    JA PT_NEXT
    MOV CX,POINT_Y
    CMP CX,[SI+2]
    JB PT_NEXT
    CMP CX,[SI+6]
    JBE PT_DONE
PT_NEXT:
    ADD SI,16
    INC AL
    CMP AL,BTN_COUNT
    JBE PT_BUTTON
    XOR AL,AL
PT_DONE:
    POP SI
    POP DX
    POP CX
    RET
POINT_TARGET ENDP

; AL = button now under the pointer; the old and the new one are redrawn.
SET_HOVER PROC NEAR
    CMP AL,HOVER_BTN
    JE SH_DONE
    PUSH AX
    MOV AH,HOVER_BTN
    MOV HOVER_BTN,AL
    OR AH,AH
    JZ SH_NEW
    PUSH AX
    MOV AL,AH
    CALL DRAW_BUTTON
    POP AX
SH_NEW:
    OR AL,AL
    JZ SH_POP
    CALL DRAW_BUTTON
SH_POP:
    POP AX
SH_DONE:
    RET
SET_HOVER ENDP

; ------------------------------------------------------------------
; Borrowing the driver
; ------------------------------------------------------------------

; CF = 0 when an INT 33H driver is present.  Function 24H (version) only
; reads; the reset functions would disturb the foreground program.
MOUSE_FIND PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH ES
    XOR AX,AX
    MOV ES,AX
    LES BX,DWORD PTR ES:[33H*4]
    MOV AX,ES
    OR AX,BX
    JZ MF_NONE                      ; no vector at all
    CMP BYTE PTR ES:[BX],0CFH
    JE MF_NONE                      ; vector points at a bare IRET
    MOV AX,0024H
    XOR BX,BX
    INT 33H
    OR BX,BX                        ; BX = driver version
    JZ MF_NONE
    CLC
    JMP SHORT MF_DONE
MF_NONE:
    STC
MF_DONE:
    POP ES
    POP DX
    POP CX
    POP BX
    POP AX
    RET
MOUSE_FIND ENDP

; Before the switch to mode 13H: find the driver and save its state.
MOUSE_SAVE PROC NEAR
    MOV MOUSE_OK,0
    MOV MSTATE_OK,0
    MOV HOVER_BTN,0
IFDEF NOVIDEO
    RET
ENDIF
    CALL MOUSE_FIND
    JC MS_DONE
    MOV MOUSE_OK,1
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH ES
    MOV AX,0015H                    ; size of the state buffer
    XOR BX,BX
    INT 33H
    OR BX,BX
    JZ MS_POP
    CMP BX,MSTATE_MAX
    JA MS_POP                       ; too big: the handler is still put back
    PUSH CS
    POP ES
    MOV DX,OFFSET MSTATE
    MOV AX,0016H                    ; save the state to ES:DX
    INT 33H
    MOV MSTATE_OK,1
MS_POP:
    POP ES
    POP DX
    POP CX
    POP BX
    POP AX
MS_DONE:
    RET
MOUSE_SAVE ENDP

; After the board is drawn: our handler in, range of mode 13H, pointer on.
MOUSE_ATTACH PROC NEAR
    CMP MOUSE_OK,0
    JE MA_DONE
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH ES
    PUSH CS
    POP ES
    MOV DX,OFFSET MOUSE_EVENT
    MOV CX,EV_MASK
    MOV AX,0014H                    ; swap handlers: the old one comes back
    INT 33H                         ; in CX and ES:DX
    MOV OLD_MASK,CX
    MOV WORD PTR OLD_HANDLER,DX
    MOV WORD PTR OLD_HANDLER+2,ES
    MOV AX,0007H                    ; x range 0-639 (two units per pixel)
    XOR CX,CX
    MOV DX,639
    INT 33H
    MOV AX,0008H                    ; y range 0-199
    XOR CX,CX
    MOV DX,199
    INT 33H
    MOV MOUSE_ON,1
    MOV AX,0001H                    ; show the pointer
    INT 33H
    POP ES
    POP DX
    POP CX
    POP BX
    POP AX
MA_DONE:
    RET
MOUSE_ATTACH ENDP

; Before leaving mode 13H: pointer off, the old handler back in place.
MOUSE_DETACH PROC NEAR
    CMP MOUSE_ON,0
    JE MDT_DONE
    MOV MOUSE_ON,0
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH ES
    MOV AX,0002H
    INT 33H
    MOV CX,OLD_MASK
    LES DX,OLD_HANDLER
    MOV AX,000CH
    INT 33H
    POP ES
    POP DX
    POP CX
    POP BX
    POP AX
MDT_DONE:
    RET
MOUSE_DETACH ENDP

; Back in text mode: the saved state (position, range, pointer, handler).
MOUSE_RESTORE PROC NEAR
    CMP MSTATE_OK,0
    JE MR_DONE
    MOV MSTATE_OK,0
    PUSH AX
    PUSH DX
    PUSH ES
    PUSH CS
    POP ES
    MOV DX,OFFSET MSTATE
    MOV AX,0017H
    INT 33H
    POP ES
    POP DX
    POP AX
MR_DONE:
    RET
MOUSE_RESTORE ENDP

; Pointer off / on around every drawing while it is shown.  The driver
; counts the calls, so the pairs may nest.
MOUSE_HIDE PROC NEAR
    CMP MOUSE_ON,0
    JE MH_DONE
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    MOV AX,0002H
    INT 33H
    POP DX
    POP CX
    POP BX
    POP AX
MH_DONE:
    RET
MOUSE_HIDE ENDP

MOUSE_SHOW PROC NEAR
    CMP MOUSE_ON,0
    JE MSH_DONE
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    MOV AX,0001H
    INT 33H
    POP DX
    POP CX
    POP BX
    POP AX
MSH_DONE:
    RET
MOUSE_SHOW ENDP

RESSEG ENDS
    END
