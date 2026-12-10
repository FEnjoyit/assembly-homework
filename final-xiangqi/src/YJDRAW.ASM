; YJDRAW.ASM - VGA mode 13H drawing for YIJIAN.
; All drawing goes through clipped primitives.  A full redraw uses the
; whole screen as clip rectangle; redrawing one square sets the clip
; rectangle to that square's 21x21 box and runs the same board code, so
; both paths always produce the same pixels.  The cursor is drawn with
; XOR into palette entries 32-63, so it can be removed exactly.
; The menu screens (YJMENU.ASM) use the same primitives.
    INCLUDE YJDEFS.INC
    INCLUDE YJGLYPH.INC

XOR_MASK    EQU 20H                 ; palette entries C_ are in YJDEFS.INC

VGA_SEG     EQU 0A000H
TITLE_Y     EQU 3                   ; side panel rows
LINE1_Y     EQU 21
BLACK_Y     EQU 24
RED_Y       EQU 42
LINE2_Y     EQU 60
TURN_Y      EQU 63
NOTE_Y      EQU 80
STAT_Y      EQU 97                  ; buttons from y = 117
CLOCK_X     EQU 256

RESSEG SEGMENT PARA PUBLIC 'RES'
    ASSUME CS:RESSEG,DS:RESSEG
    EXTRN BOARD:BYTE,SQFLAGS:BYTE,SIDE:BYTE,PLY:WORD,PIECE_GLYPH:BYTE
    EXTRN GLYPHS:BYTE,SQ_SPLIT:NEAR
    EXTRN CUR_SQ:BYTE,SEL_SQ:BYTE,HINT_N:BYTE,HINTS:BYTE
    EXTRN LAST_FROM:BYTE,LAST_TO:BYTE,CHECK_SQ:BYTE,GAME_STATE:BYTE
    EXTRN CONFIRM_NEW:BYTE,NOTE_TXT:BYTE,CLOCK:WORD
    EXTRN HOVER_BTN:BYTE,MOUSE_HIDE:NEAR,MOUSE_SHOW:NEAR
    EXTRN VISIBLE:BYTE,SCREEN:BYTE,SANDBOX:BYTE,SB_START:WORD
    EXTRN IS_AI_TURN:NEAR,GAME_MODE:BYTE,RP_AUTO:BYTE,RP_ERROR:BYTE
    EXTRN RP_TOTAL:WORD,APPEND_NUM:NEAR
    EXTRN PZ_STATE:NEAR,PZ_MOVES:NEAR,PZ_LEVEL:BYTE,PZ_LIMITS:BYTE
    PUBLIC FONT16,DRAW_ALL,REDRAW_SQ,CURSOR_SHOW,CURSOR_HIDE,IS_HINT
    PUBLIC DRAW_TURN,DRAW_NOTE,DRAW_STATUS,DRAW_CLOCK,DRAW_CLOCKS
    PUBLIC DRAW_BUTTON,BUTTONS,CUR_ON,DRAW_PZ_ROWS
    ; primitives for the menu screens
    PUBLIC SET_PALETTE,CLIP_FULL,FILL_RECT,HLINE,DRAW_TEXT,TEXT_WIDTH
    PUBLIC GLYPH,BIG_GLYPH,DISC,DISC_RIM,DISC_FACE

FONT16      DD 0                    ; 8x16 ROM font, set by the installer
CLIP_X0     DW 0
CLIP_Y0     DW 0
CLIP_X1     DW 319
CLIP_Y1     DW 199
R_X0        DW 0                    ; rectangle for XOR_RECT
R_Y0        DW 0
R_X1        DW 0
R_Y1        DW 0
CUR_CX      DW 0
CUR_CY      DW 0
CUR_ON      DB 0
BG_BITS     DW 0                    ; BIG_GLYPH: bits left in the row
BG_X        DW 0                    ; left edge of the glyph
BG_SCALE    DW 0                    ; pixels per glyph dot
DC_RIM      DB 0                    ; colours chosen by DRAW_CONTENT
DC_FACE     DB 0
SHOWN_SEC   DW 0FFFFH,0FFFFH        ; clock seconds on screen: Red, Black
CLOCK_TXT   DB '00:00',0
NUM_TXT     DB 8 DUP(0)

PALETTE     DB  0, 0, 0,  52,40,22,  22,12, 4,  61,57,46   ; 0-3
            DB 56, 6, 6,   4, 4, 4,  34,20, 8,   8,28,60   ; 4-7
            DB  8,44,16,  60,42, 6,   8,10,16,  56,56,52   ; 8-11
            DB 28,30,36,  63,10,10,  62,50,14,  63,63,63   ; 12-15
            DB 44,52,63,  46,62,46,  63,42,42,  15,18,28   ; 16-19
            DB 26,32,48,  63,26,22,  46,36,12,  36,38,44   ; 20-23
            DB 30,56,63                                    ; 24
PAL_COUNT   EQU 25
; In the sandbox C_WOOD and C_LINE get these instead: the whole board
; turns dark blue with light blue lines, nothing has to be redrawn for it.
SAND_RGB    DB  6,16,30,  30,50,63

; Half widths of filled circles for dy = -9 .. 9 (0FFH = no pixels)
DISC_RIM    DB 3,5,6,7,8,8,9,9,9,9,9,9,9,8,8,7,6,5,3
DISC_FACE   DB 0FFH,1,4,5,6,7,7,7,8,8,8,7,7,7,6,5,4,1,0FFH
DISC_DOT    DB 6 DUP(0FFH),1,2,3,3,3,2,1,6 DUP(0FFH)
DISC_RING   DB 5 DUP(0FFH),2,3,4,4,4,4,4,3,2,5 DUP(0FFH)
DISC_HOLE   DB 7 DUP(0FFH),1,2,2,2,1,7 DUP(0FFH)

; Board lines.  Grid point (file f, rank r) is at x = 20 + 20f,
; y = 190 - 20r.  Horizontal: x0, x1, y.  Vertical: x, y0, y1.
H_LINES     DW 14,186,4, 14,186,5, 14,186,195, 14,186,196
            DW 20,180,10, 20,180,30, 20,180,50, 20,180,70, 20,180,90
            DW 20,180,110, 20,180,130, 20,180,150, 20,180,170, 20,180,190
H_COUNT     EQU 14
V_LINES     DW 14,4,196, 15,4,196, 185,4,196, 186,4,196
            DW 20,10,190, 180,10,190
            DW 40,10,90, 40,110,190, 60,10,90, 60,110,190
            DW 80,10,90, 80,110,190, 100,10,90, 100,110,190
            DW 120,10,90, 120,110,190, 140,10,90, 140,110,190
            DW 160,10,90, 160,110,190
V_COUNT     EQU 20
DIAGS       DW 80,10,1, 120,10,-1, 80,150,1, 120,150,-1     ; x, y, dx
RIVER       DW 40,92,G_CHU, 64,92,G_HE, 120,92,G_HAN, 144,92,G_JIE
MARKS       DB 1,2, 7,2, 1,7, 7,7                           ; cannon points
            DB 0,3, 2,3, 4,3, 6,3, 8,3, 0,6, 2,6, 4,6, 6,6, 8,6   ; pawns
MARK_COUNT  EQU 14
; Cursor corners: x0, y0, x1, y1 relative to the grid point
CORNERS     DW -10,-10,-6,-9, -10,-8,-9,-6, 6,-10,10,-9, 9,-8,10,-6
            DW -10,9,-6,10, -10,6,-9,8, 6,9,10,10, 9,6,10,8

TXT_TITLE   DB GLYPH_TAG+G_YI,GLYPH_TAG+G_JIAN,GLYPH_TAG+G_XIANG_B,GLYPH_TAG+G_QI,0
TXT_SANDBOX DB GLYPH_TAG+G_TUI_P,GLYPH_TAG+G_YAN,GLYPH_TAG+G_SHA_S,GLYPH_TAG+G_PAN,0
TXT_LEAVE   DB GLYPH_TAG+G_TUI,GLYPH_TAG+G_CHU_O,GLYPH_TAG+G_TUI_P,GLYPH_TAG+G_YAN,0
TRY_TXT     DB GLYPH_TAG+G_SHI_T,GLYPH_TAG+G_ZOU,' ',8 DUP(0)    ; trial moves
TXT_BLACK   DB GLYPH_TAG+G_HEI,GLYPH_TAG+G_FANG,0
TXT_RED     DB GLYPH_TAG+G_HONG,GLYPH_TAG+G_FANG,0
TXT_RTURN   DB GLYPH_TAG+G_HONG,GLYPH_TAG+G_FANG,GLYPH_TAG+G_ZOU,GLYPH_TAG+G_QI,0
TXT_BTURN   DB GLYPH_TAG+G_HEI,GLYPH_TAG+G_FANG,GLYPH_TAG+G_ZOU,GLYPH_TAG+G_QI,0
; endgame challenges: title, result rows, the hint after a failure
TXT_PUZZLE  DB GLYPH_TAG+G_CAN,GLYPH_TAG+G_JU,GLYPH_TAG+G_CHUANG,GLYPH_TAG+G_GUAN,0
TXT_PZ_WON  DB GLYPH_TAG+G_CHUANG,GLYPH_TAG+G_GUAN,GLYPH_TAG+G_CHENG,GLYPH_X,G_GONG,0
TXT_PZ_FAIL DB GLYPH_TAG+G_CHUANG,GLYPH_TAG+G_GUAN,GLYPH_X,G_SHI_L,GLYPH_X,G_BAI,0
TXT_RETRY   DB 'R ',GLYPH_TAG+G_ZAI,GLYPH_TAG+G_SHI_T,0
PZ_ROW_TXT  DB 24 DUP(0)
TXT_THINK   DB GLYPH_TAG+G_DIAN_D,GLYPH_TAG+G_NAO,GLYPH_TAG+G_SI,GLYPH_TAG+G_KAO,0
TXT_RWIN    DB GLYPH_TAG+G_HONG,GLYPH_TAG+G_FANG,GLYPH_TAG+G_SHENG,0
TXT_BWIN    DB GLYPH_TAG+G_HEI,GLYPH_TAG+G_FANG,GLYPH_TAG+G_SHENG,0
TXT_CHECK   DB GLYPH_TAG+G_JIANG,GLYPH_TAG+G_JUN,0
TXT_MATE    DB GLYPH_TAG+G_JUE,GLYPH_TAG+G_SHA,0
TXT_LONG    DB GLYPH_TAG+G_CHANG,GLYPH_TAG+G_JIANG,GLYPH_TAG+G_FU_L,0
TXT_STALE   DB GLYPH_TAG+G_KUN,GLYPH_TAG+G_BI,0
TXT_CONFIRM DB GLYPH_TAG+G_ZAI,GLYPH_TAG+G_AN,GLYPH_TAG+G_N1,GLYPH_TAG+G_CI
            DB GLYPH_TAG+G_XIN,GLYPH_TAG+G_JU,0     ; press New game once more
TXT_ARROW   DB 10H,0
TXT_K_U     DB 'U',0
TXT_K_M     DB 'M',0
TXT_K_T     DB 'T',0
TXT_K_ESC   DB 'Esc',0
TXT_K_F12   DB 'F12',0
TXT_UNDO    DB GLYPH_TAG+G_HUI,GLYPH_TAG+G_QI,0
TXT_MENU    DB GLYPH_TAG+G_CAI,GLYPH_TAG+G_DAN,0
TXT_CANCEL  DB GLYPH_TAG+G_QU,GLYPH_TAG+G_XIAO,0
TXT_HIDE    DB GLYPH_TAG+G_SHOU,GLYPH_TAG+G_QI2,0

; Panel buttons, numbered from 1 (BTN_COUNT in YJDEFS.INC):
; x0, y0, x1, y1, x of the key name, x of the label, key name, label.
; YJMOUSE uses the same rectangles to find the button under the pointer.
; Button BTN_SANDBOX says TXT_LEAVE instead while the sandbox is open.
TXT_REPLAY  DB GLYPH_TAG+G_QI,GLYPH_TAG+G_PU,GLYPH_TAG+G_FU,GLYPH_TAG+G_PAN,0
TXT_PREV    DB GLYPH_TAG+G_QIAN,GLYPH_TAG+G_BU,0
TXT_NEXT    DB GLYPH_TAG+G_HOU,GLYPH_TAG+G_BU,0
TXT_AUTO    DB GLYPH_TAG+G_ZI_D,GLYPH_TAG+G_DONG,0
TXT_BACK    DB GLYPH_TAG+G_FAN,GLYPH_TAG+G_HUI_B,0
TXT_SPACE   DB 'Space',0
TXT_ARROWL  DB 1BH,0
TXT_ARROWR  DB 1AH,0
TXT_BADREC  DB 'Invalid move',0
TXT_STEP    DB GLYPH_TAG+G_ZOU,GLYPH_TAG+G_QI,0
TXT_PROGRESS DB 16 DUP(0)
RP_BUTTONS  DW 204,117,257,134,209,221,TXT_ARROWL,TXT_PREV
            DW 262,117,315,134,267,279,TXT_ARROWR,TXT_NEXT
            DW 204,137,315,154,224,236,TXT_K_T,TXT_SANDBOX
            DW 204,157,315,174,218,264,TXT_SPACE,TXT_AUTO
            DW 204,177,315,194,230,258,TXT_K_ESC,TXT_BACK
BUTTONS     DW 204,117,257,134, 209,221, TXT_K_U,TXT_UNDO
            DW 262,117,315,134, 267,279, TXT_K_M,TXT_MENU
            DW 204,137,315,154, 224,236, TXT_K_T,TXT_SANDBOX
            DW 204,157,315,174, 230,258, TXT_K_ESC,TXT_CANCEL
            DW 204,177,315,194, 230,258, TXT_K_F12,TXT_HIDE

; ------------------------------------------------------------------
; Primitives.  ES = VGA_SEG.  Coordinates are signed words.
; ------------------------------------------------------------------

CLIP_FULL PROC NEAR
    MOV CLIP_X0,0
    MOV CLIP_Y0,0
    MOV CLIP_X1,319
    MOV CLIP_Y1,199
    RET
CLIP_FULL ENDP

; AX = x, DX = y -> DI = y * 320 + x
PIX_ADDR PROC NEAR
    PUSH CX
    PUSH DX
    MOV DI,DX
    MOV CL,6
    SHL DI,CL                       ; y * 64
    MOV DH,DL
    XOR DL,DL                       ; y * 256
    ADD DI,DX
    ADD DI,AX
    POP DX
    POP CX
    RET
PIX_ADDR ENDP

; AX = x, DX = y, CL = colour
PSET PROC NEAR
    CMP AX,CLIP_X0
    JL PSET_OUT
    CMP AX,CLIP_X1
    JG PSET_OUT
    CMP DX,CLIP_Y0
    JL PSET_OUT
    CMP DX,CLIP_Y1
    JG PSET_OUT
    PUSH DI
    CALL PIX_ADDR
    MOV ES:[DI],CL
    POP DI
PSET_OUT:
    RET
PSET ENDP

; AX = x0, BX = x1, DX = y, CL = colour
HLINE PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DI
    CMP DX,CLIP_Y0
    JL HL_OUT
    CMP DX,CLIP_Y1
    JG HL_OUT
    CMP AX,CLIP_X0
    JGE HL_LEFT_OK
    MOV AX,CLIP_X0
HL_LEFT_OK:
    CMP BX,CLIP_X1
    JLE HL_RIGHT_OK
    MOV BX,CLIP_X1
HL_RIGHT_OK:
    CMP AX,BX
    JG HL_OUT
    CALL PIX_ADDR
    SUB BX,AX
    INC BX
    MOV AL,CL
    MOV CX,BX
    REP STOSB
HL_OUT:
    POP DI
    POP CX
    POP BX
    POP AX
    RET
HLINE ENDP

; AX = x, DX = y0, BX = y1, CL = colour
VLINE PROC NEAR
    PUSH BX
    PUSH DX
    PUSH DI
    CMP AX,CLIP_X0
    JL VL_OUT
    CMP AX,CLIP_X1
    JG VL_OUT
    CMP DX,CLIP_Y0
    JGE VL_TOP_OK
    MOV DX,CLIP_Y0
VL_TOP_OK:
    CMP BX,CLIP_Y1
    JLE VL_BOTTOM_OK
    MOV BX,CLIP_Y1
VL_BOTTOM_OK:
    CMP DX,BX
    JG VL_OUT
    CALL PIX_ADDR
    SUB BX,DX
    INC BX
VL_PIXEL:
    MOV ES:[DI],CL
    ADD DI,320
    DEC BX
    JNZ VL_PIXEL
VL_OUT:
    POP DI
    POP DX
    POP BX
    RET
VLINE ENDP

; AX = x0, DX = y0, BX = x1, SI = y1, CL = colour
FILL_RECT PROC NEAR
    PUSH DX
FR_ROW:
    CMP DX,SI
    JG FR_DONE
    CALL HLINE
    INC DX
    JMP FR_ROW
FR_DONE:
    POP DX
    RET
FILL_RECT ENDP

; XOR the rectangle R_X0..R_X1 x R_Y0..R_Y1 (clipped) with XOR_MASK.
XOR_RECT PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    MOV AX,R_X0
    MOV BX,R_X1
    MOV DX,R_Y0
    MOV SI,R_Y1
    CMP AX,CLIP_X0
    JGE XR_A
    MOV AX,CLIP_X0
XR_A:
    CMP BX,CLIP_X1
    JLE XR_B
    MOV BX,CLIP_X1
XR_B:
    CMP DX,CLIP_Y0
    JGE XR_C
    MOV DX,CLIP_Y0
XR_C:
    CMP SI,CLIP_Y1
    JLE XR_D
    MOV SI,CLIP_Y1
XR_D:
    CMP AX,BX
    JG XR_OUT
    CMP DX,SI
    JG XR_OUT
    SUB BX,AX
    INC BX                          ; width
XR_ROW:
    CALL PIX_ADDR
    MOV CX,BX
XR_PIXEL:
    XOR BYTE PTR ES:[DI],XOR_MASK
    INC DI
    LOOP XR_PIXEL
    INC DX
    CMP DX,SI
    JLE XR_ROW
XR_OUT:
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
XOR_RECT ENDP

; Filled circle: AX = centre x, DX = centre y, SI -> 19 half widths, CL = colour
DISC PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    MOV BP,AX
    SUB DX,9
    MOV DI,19
DISC_ROW:
    MOV BL,[SI]
    CMP BL,0FFH
    JE DISC_NEXT
    XOR BH,BH
    MOV AX,BP
    SUB AX,BX
    ADD BX,BP
    CALL HLINE
DISC_NEXT:
    INC SI
    INC DX
    DEC DI
    JNZ DISC_ROW
    POP BP
    POP DI
    POP SI
    POP DX
    POP BX
    POP AX
    RET
DISC ENDP

; 41-pixel 45-degree line: AX = x, DX = y, BX = x step (+1/-1), CL = colour
DIAG PROC NEAR
    PUSH AX
    PUSH DX
    PUSH DI
    MOV DI,DX
    ADD DI,40
    CMP DI,CLIP_Y0
    JL DIAG_OUT
    CMP DX,CLIP_Y1
    JG DIAG_OUT
    MOV DI,41
DIAG_PIXEL:
    CALL PSET
    ADD AX,BX
    INC DX
    DEC DI
    JNZ DIAG_PIXEL
DIAG_OUT:
    POP DI
    POP DX
    POP AX
    RET
DIAG ENDP

; 16x16 glyph: AX = x, DX = y (top left), BL = glyph number, CL = colour
GLYPH PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    MOV SI,AX
    ADD SI,15
    CMP SI,CLIP_X0
    JL GLYPH_OUT
    CMP AX,CLIP_X1
    JG GLYPH_OUT
    MOV SI,DX
    ADD SI,15
    CMP SI,CLIP_Y0
    JL GLYPH_OUT
    CMP DX,CLIP_Y1
    JG GLYPH_OUT
    XOR BH,BH
    MOV SI,BX
    PUSH CX
    MOV CL,5
    SHL SI,CL                       ; 32 bytes per glyph
    POP CX
    ADD SI,OFFSET GLYPHS
    MOV BP,AX
    MOV DI,16
GLYPH_ROW:
    MOV BH,[SI]
    MOV BL,[SI+1]
    ADD SI,2
    MOV AX,BP
GLYPH_BIT:
    SHL BX,1
    JNC GLYPH_SKIP
    CALL PSET
GLYPH_SKIP:
    INC AX
    OR BX,BX
    JNZ GLYPH_BIT
    INC DX
    DEC DI
    JNZ GLYPH_ROW
GLYPH_OUT:
    POP BP
    POP DI
    POP SI
    POP DX
    POP BX
    POP AX
    RET
GLYPH ENDP

; Glyph enlarged: every dot becomes a CH x CH block (title of the menu).
; AX = x, DX = y (top left), BL = glyph number, CL = colour, CH = scale
BIG_GLYPH PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    MOV BG_X,AX
    MOV AL,CH
    XOR AH,AH
    MOV BG_SCALE,AX
    XOR BH,BH
    MOV DI,BX
    PUSH CX
    MOV CL,5
    SHL DI,CL                       ; 32 bytes per glyph
    POP CX
    ADD DI,OFFSET GLYPHS
    MOV BP,16                       ; rows
BGL_ROW:
    MOV AH,[DI]
    MOV AL,[DI+1]
    ADD DI,2
    MOV BG_BITS,AX
    MOV AX,BG_X
BGL_DOT:
    SHL BG_BITS,1
    JNC BGL_SKIP
    MOV BX,BG_SCALE                 ; block AX .. AX+s-1, DX .. DX+s-1
    DEC BX
    MOV SI,DX
    ADD SI,BX
    ADD BX,AX
    CALL FILL_RECT
BGL_SKIP:
    ADD AX,BG_SCALE
    CMP BG_BITS,0
    JNE BGL_DOT
    ADD DX,BG_SCALE
    DEC BP
    JNZ BGL_ROW
    POP BP
    POP DI
    POP SI
    POP DX
    POP BX
    POP AX
    RET
BIG_GLYPH ENDP

; 8x16 ROM character: AX = x, DX = y, BL = character, CL = colour
CHAR16 PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH BP
    MOV BP,AX
    XOR BH,BH
    PUSH CX
    MOV CL,4
    SHL BX,CL
    POP CX
    ADD BX,WORD PTR FONT16
    MOV DI,16
CHAR_ROW:
    MOV SI,WORD PTR FONT16+2
    PUSH DS
    MOV DS,SI
    MOV AH,[BX]
    POP DS
    INC BX
    XOR AL,AL
    MOV SI,AX                       ; row bits in the high byte
    MOV AX,BP
CHAR_BIT:
    SHL SI,1
    JNC CHAR_SKIP
    CALL PSET
CHAR_SKIP:
    INC AX
    OR SI,SI
    JNZ CHAR_BIT
    INC DX
    DEC DI
    JNZ CHAR_ROW
    POP BP
    POP DI
    POP SI
    POP DX
    POP BX
    POP AX
    RET
CHAR16 ENDP

; Text string: AX = x, DX = y, CL = colour, SI -> string.  AX advances.
DRAW_TEXT PROC NEAR
    PUSH BX
    PUSH SI
DT_NEXT:
    MOV BL,[SI]
    INC SI
    OR BL,BL
    JZ DT_DONE
    CMP BL,GLYPH_X
    JNE DT_TAG
    MOV BL,[SI]                     ; glyph 128-255: its number follows
    INC SI
    JMP SHORT DT_GLYPH
DT_TAG:
    TEST BL,GLYPH_TAG
    JZ DT_ASCII
    AND BL,7FH
DT_GLYPH:
    CALL GLYPH
    ADD AX,16
    JMP DT_NEXT
DT_ASCII:
    CALL CHAR16
    ADD AX,8
    JMP DT_NEXT
DT_DONE:
    POP SI
    POP BX
    RET
DRAW_TEXT ENDP

; SI -> string -> BX = width in pixels
TEXT_WIDTH PROC NEAR
    PUSH AX
    PUSH SI
    XOR BX,BX
TW_NEXT:
    MOV AL,[SI]
    INC SI
    OR AL,AL
    JZ TW_DONE
    ADD BX,8
    CMP AL,GLYPH_X
    JNE TW_TAG
    INC SI                          ; skip the glyph number
    JMP SHORT TW_WIDE
TW_TAG:
    TEST AL,GLYPH_TAG
    JZ TW_NEXT
TW_WIDE:
    ADD BX,8
    JMP TW_NEXT
TW_DONE:
    POP SI
    POP AX
    RET
TEXT_WIDTH ENDP

; Text centred in the side panel: DX = y, CL = colour, SI -> string
CENTRE_TEXT PROC NEAR
    PUSH AX
    PUSH BX
    CALL TEXT_WIDTH
    SHR BX,1
    MOV AX,260
    SUB AX,BX
    CALL DRAW_TEXT
    POP BX
    POP AX
    RET
CENTRE_TEXT ENDP

; Clear one 16-pixel text row of the side panel: DX = y
CLEAR_ROW PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH SI
    MOV AX,204
    MOV BX,315
    MOV SI,DX
    ADD SI,15
    MOV CL,C_PANEL
    CALL FILL_RECT
    POP SI
    POP CX
    POP BX
    POP AX
    RET
CLEAR_ROW ENDP

; ------------------------------------------------------------------
; Board
; ------------------------------------------------------------------

; BL = square -> AX = x, DX = y of its grid point
SQ_XY PROC NEAR
    PUSH BX
    PUSH CX
    MOV AL,BL
    CALL SQ_SPLIT                   ; CH = rank, CL = file
    MOV AL,CL
    MOV AH,20
    MUL AH
    ADD AX,20
    PUSH AX
    MOV AL,CH
    MOV AH,20
    MUL AH
    MOV DX,190
    SUB DX,AX
    POP AX
    POP CX
    POP BX
    RET
SQ_XY ENDP

; Lines, palace diagonals, river text and position marks, clipped.
DRAW_STATIC PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH BP
    MOV CL,C_LINE
    MOV SI,OFFSET H_LINES
    MOV BP,H_COUNT
DS_HLINE:
    MOV AX,[SI]
    MOV BX,[SI+2]
    MOV DX,[SI+4]
    CALL HLINE
    ADD SI,6
    DEC BP
    JNZ DS_HLINE
    MOV SI,OFFSET V_LINES
    MOV BP,V_COUNT
DS_VLINE:
    MOV AX,[SI]
    MOV DX,[SI+2]
    MOV BX,[SI+4]
    CALL VLINE
    ADD SI,6
    DEC BP
    JNZ DS_VLINE
    MOV SI,OFFSET DIAGS
    MOV BP,4
DS_DIAG:
    MOV AX,[SI]
    MOV DX,[SI+2]
    MOV BX,[SI+4]
    CALL DIAG
    ADD SI,6
    DEC BP
    JNZ DS_DIAG
    MOV SI,OFFSET RIVER
    MOV BP,4
DS_RIVER:
    MOV AX,[SI]
    MOV DX,[SI+2]
    MOV BL,[SI+4]
    CALL GLYPH
    ADD SI,6
    DEC BP
    JNZ DS_RIVER
    MOV SI,OFFSET MARKS
    MOV BP,MARK_COUNT
DS_MARK:
    CALL MARK
    ADD SI,2
    DEC BP
    JNZ DS_MARK
    POP BP
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_STATIC ENDP

; Little corner marks around a cannon or pawn point.
; SI -> file, rank; CL = colour.  No marks beyond the board edge.
MARK PROC NEAR
    PUSH AX
    PUSH BX
    PUSH DX
    PUSH DI
    PUSH BP
    MOV AL,[SI]
    MOV AH,20
    MUL AH
    ADD AX,20
    MOV BP,AX                       ; BP = x
    MOV AL,[SI+1]
    MOV AH,20
    MUL AH
    MOV DI,190
    SUB DI,AX                       ; DI = y
    CMP BYTE PTR [SI],0
    JE MK_RIGHT
    MOV AX,BP                       ; left-hand marks
    SUB AX,6
    MOV BX,BP
    SUB BX,3
    MOV DX,DI
    SUB DX,3
    CALL HLINE
    MOV DX,DI
    ADD DX,3
    CALL HLINE
    MOV AX,BP
    SUB AX,3
    MOV DX,DI
    SUB DX,6
    MOV BX,DI
    SUB BX,3
    CALL VLINE
    MOV DX,DI
    ADD DX,3
    MOV BX,DI
    ADD BX,6
    CALL VLINE
MK_RIGHT:
    CMP BYTE PTR [SI],8
    JE MK_DONE
    MOV AX,BP                       ; right-hand marks
    ADD AX,3
    MOV BX,BP
    ADD BX,6
    MOV DX,DI
    SUB DX,3
    CALL HLINE
    MOV DX,DI
    ADD DX,3
    CALL HLINE
    MOV AX,BP
    ADD AX,3
    MOV DX,DI
    SUB DX,6
    MOV BX,DI
    SUB BX,3
    CALL VLINE
    MOV DX,DI
    ADD DX,3
    MOV BX,DI
    ADD BX,6
    CALL VLINE
MK_DONE:
    POP BP
    POP DI
    POP DX
    POP BX
    POP AX
    RET
MARK ENDP

; BL = square -> CF = 1 if it is a legal target of the selected piece.
IS_HINT PROC NEAR
    PUSH CX
    PUSH SI
    XOR CH,CH
    MOV CL,HINT_N
    JCXZ IH_NO
    MOV SI,OFFSET HINTS
IH_SCAN:
    CMP BL,[SI]
    JE IH_YES
    INC SI
    LOOP IH_SCAN
IH_NO:
    CLC
    JMP SHORT IH_DONE
IH_YES:
    STC
IH_DONE:
    POP SI
    POP CX
    RET
IS_HINT ENDP

; Piece or marker on square BL.  Rim and face colours show, in rising
; priority: last move, capturable target, king in check, selected piece.
; An empty square shows a green dot when the selected piece may go
; there, or an orange ring where the last move started.
DRAW_CONTENT PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    CALL SQ_XY
    XOR BH,BH
    MOV CH,BOARD[BX]
    OR CH,CH
    JNZ DC_PIECE
    JMP DC_EMPTY
DC_PIECE:
    MOV DC_RIM,C_EDGE
    MOV DC_FACE,C_FACE
    CMP BL,LAST_TO
    JNE DC_TEST_HINT
    MOV DC_RIM,C_LAST
DC_TEST_HINT:
    CALL IS_HINT
    JNC DC_TEST_CHECK
    MOV DC_RIM,C_HINT
    MOV DC_FACE,C_FACE_HIT
DC_TEST_CHECK:
    CMP BL,CHECK_SQ
    JNE DC_TEST_SEL
    MOV DC_RIM,C_CHECK
    MOV DC_FACE,C_FACE_CHK
DC_TEST_SEL:
    CMP BL,SEL_SQ
    JNE DC_PAINT
    MOV DC_RIM,C_SEL
    MOV DC_FACE,C_FACE_SEL
DC_PAINT:
    MOV CL,DC_RIM
    MOV SI,OFFSET DISC_RIM
    CALL DISC
    MOV CL,DC_FACE
    MOV SI,OFFSET DISC_FACE
    CALL DISC
    MOV BL,CH
    XOR BH,BH
    MOV CL,C_RED
    TEST BL,BLACK
    JZ DC_INK
    MOV CL,C_INK
DC_INK:
    MOV BL,PIECE_GLYPH[BX]
    SUB AX,8
    SUB DX,8
    CALL GLYPH
    JMP SHORT DC_DONE
DC_EMPTY:
    CALL IS_HINT
    JNC DC_NO_HINT
    MOV CL,C_HINT
    MOV SI,OFFSET DISC_DOT
    CALL DISC
    JMP SHORT DC_DONE
DC_NO_HINT:
    CMP BL,LAST_FROM
    JNE DC_DONE
    MOV CL,C_LAST
    MOV SI,OFFSET DISC_RING
    CALL DISC
    MOV CL,C_WOOD
    MOV SI,OFFSET DISC_HOLE
    CALL DISC
DC_DONE:
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_CONTENT ENDP

; Redraw one grid point: wood, board lines and marks, then its content,
; all clipped to the 21x21 box around it.  BL = square.
REDRAW_SQ PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    CALL SQ_XY
    MOV CX,AX
    SUB CX,10
    MOV CLIP_X0,CX
    ADD CX,20
    MOV CLIP_X1,CX
    MOV CX,DX
    SUB CX,10
    MOV CLIP_Y0,CX
    ADD CX,20
    CMP CX,199
    JLE RS_BOTTOM
    MOV CX,199
RS_BOTTOM:
    MOV CLIP_Y1,CX
    PUSH BX
    MOV AX,CLIP_X0
    MOV DX,CLIP_Y0
    MOV BX,CLIP_X1
    MOV SI,CLIP_Y1
    MOV CL,C_WOOD
    CALL FILL_RECT
    POP BX
    CALL DRAW_STATIC
    CALL DRAW_CONTENT
    CALL CLIP_FULL
    POP ES
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
REDRAW_SQ ENDP

; The whole board area (x 0-199).
DRAW_BOARD PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    CALL CLIP_FULL
    XOR AX,AX
    XOR DX,DX
    MOV BX,199
    MOV SI,199
    MOV CL,C_WOOD
    CALL FILL_RECT
    CALL DRAW_STATIC
    MOV BX,FIRST_SQ
DB_SQUARE:
    CMP SQFLAGS[BX],0
    JE DB_NEXT
    CALL DRAW_CONTENT
DB_NEXT:
    INC BX
    CMP BX,END_SQ
    JB DB_SQUARE
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_BOARD ENDP

SET_PALETTE PROC NEAR
    PUSH AX
    PUSH CX
    PUSH DX
    PUSH SI
    MOV DX,3C8H
    XOR AL,AL
    OUT DX,AL
    INC DX
    MOV SI,OFFSET PALETTE
    MOV CX,PAL_COUNT*3
SPAL_RGB:
    LODSB
    OUT DX,AL
    LOOP SPAL_RGB
    CMP SANDBOX,0
    JE SPAL_XOR
    DEC DX                          ; sandbox: other wood and line colours
    MOV AL,C_WOOD
    OUT DX,AL
    INC DX
    MOV SI,OFFSET SAND_RGB
    MOV CX,6
SPAL_SAND:
    LODSB
    OUT DX,AL
    LOOP SPAL_SAND
SPAL_XOR:
    DEC DX
    MOV AL,32                       ; entries 32-63: what the cursor XOR gives
    OUT DX,AL
    INC DX
    MOV CX,32
SPAL_CURSOR:
    MOV AL,10
    OUT DX,AL
    MOV AL,63
    OUT DX,AL
    MOV AL,50
    OUT DX,AL
    LOOP SPAL_CURSOR
    POP SI
    POP DX
    POP CX
    POP AX
    RET
SET_PALETTE ENDP

; Palette, board and side panel.  The cursor is drawn by the caller.
DRAW_ALL PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    CALL SET_PALETTE
    CALL CLIP_FULL
    CALL DRAW_BOARD
    CALL DRAW_PANEL
    MOV CUR_ON,0
    POP ES
    POP AX
    RET
DRAW_ALL ENDP

; ------------------------------------------------------------------
; Cursor: corner brackets XORed around CUR_SQ
; ------------------------------------------------------------------

CURSOR_XOR PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    MOV BL,CUR_SQ
    CALL SQ_XY
    MOV CUR_CX,AX
    MOV CUR_CY,DX
    MOV SI,OFFSET CORNERS
    MOV CX,8
CX_RECT:
    MOV AX,[SI]
    ADD AX,CUR_CX
    MOV R_X0,AX
    MOV AX,[SI+2]
    ADD AX,CUR_CY
    MOV R_Y0,AX
    MOV AX,[SI+4]
    ADD AX,CUR_CX
    MOV R_X1,AX
    MOV AX,[SI+6]
    ADD AX,CUR_CY
    MOV R_Y1,AX
    CALL XOR_RECT
    ADD SI,8
    LOOP CX_RECT
    POP ES
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
CURSOR_XOR ENDP

; Only on the board: a menu screen or a hidden board gets no cursor.
CURSOR_SHOW PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    CMP CUR_ON,0
    JNE CSH_DONE
    CMP VISIBLE,0
    JE CSH_DONE
    CMP SCREEN,SCR_GAME
    JNE CSH_DONE
    CALL CURSOR_XOR
    MOV CUR_ON,1
CSH_DONE:
    RET
CURSOR_SHOW ENDP

CURSOR_HIDE PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    CMP CUR_ON,0
    JE CHD_DONE
    CALL CURSOR_XOR
    MOV CUR_ON,0
CHD_DONE:
    RET
CURSOR_HIDE ENDP

; ------------------------------------------------------------------
; Side panel (x 200-319)
; ------------------------------------------------------------------

DRAW_PANEL PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    MOV AX,200
    XOR DX,DX
    MOV BX,319
    MOV SI,199
    MOV CL,C_PANEL
    CALL FILL_RECT
    MOV DX,TITLE_Y
    MOV CL,C_GOLD
    MOV SI,OFFSET TXT_TITLE
    CMP GAME_MODE,MODE_REPLAY
    JNE DP_PZ_TITLE
    MOV SI,OFFSET TXT_REPLAY
DP_PZ_TITLE:
    CMP GAME_MODE,MODE_PUZZLE
    JNE DP_KIND
    MOV SI,OFFSET TXT_PUZZLE
DP_KIND:
    CMP SANDBOX,0
    JE DP_TITLE
    MOV CL,C_TRY                    ; the sandbox says so at the top
    MOV SI,OFFSET TXT_SANDBOX
DP_TITLE:
    CALL CENTRE_TEXT
    MOV AX,208
    MOV BX,311
    MOV CL,C_DIM
    MOV DX,LINE1_Y
    CALL HLINE
    MOV DX,LINE2_Y
    CALL HLINE
    CALL PZ_PANEL
    JNC DP_NOT_PZ
    CALL DRAW_PZ_ROWS               ; level and result instead of clocks
    JMP DP_BTNS
DP_NOT_PZ:
    CMP GAME_MODE,MODE_REPLAY
    JNE DP_LIVE
    CMP SANDBOX,0
    JNE DP_LIVE
    PUSH DI
    MOV DI,OFFSET TXT_PROGRESS
    MOV AX,PLY
    CALL APPEND_NUM
    MOV BYTE PTR [DI],'/'
    INC DI
    MOV AX,RP_TOTAL
    CALL APPEND_NUM
    POP DI
    MOV DX,BLACK_Y
    MOV SI,OFFSET TXT_PROGRESS
    MOV CL,C_TEXT
    CALL CENTRE_TEXT
    MOV DX,RED_Y
    MOV SI,OFFSET TXT_BADREC
    CMP RP_ERROR,0
    JNE DP_MODE
    MOV SI,OFFSET TXT_AUTO
    CMP RP_AUTO,0
    JNE DP_MODE
    MOV SI,OFFSET TXT_STEP
DP_MODE:
    MOV CL,C_GOLD
    CALL CENTRE_TEXT
    JMP SHORT DP_BTNS
DP_LIVE:
    MOV AX,216
    MOV DX,BLACK_Y
    MOV CL,C_TEXT
    MOV SI,OFFSET TXT_BLACK
    CALL DRAW_TEXT
    MOV AX,216
    MOV DX,RED_Y
    MOV CL,C_RTEXT
    MOV SI,OFFSET TXT_RED
    CALL DRAW_TEXT
DP_BTNS:
    MOV AL,1
DP_BUTTON:
    CALL DRAW_BUTTON
    INC AL
    CMP AL,BTN_COUNT
    JBE DP_BUTTON
    CALL DRAW_TURN
    CALL DRAW_NOTE
    CALL DRAW_STATUS
    CMP GAME_MODE,MODE_REPLAY
    JE DP_END
    CALL PZ_PANEL
    JC DP_END
    CALL DRAW_CLOCKS
DP_END:
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_PANEL ENDP

; AL = button 1..BTN_COUNT: a face with rounded corners, lighter while
; the mouse pointer is on it, then the key name and the label.
DRAW_BUTTON PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH ES
    MOV CX,VGA_SEG
    MOV ES,CX
    MOV CL,C_BTN
    CMP AL,HOVER_BTN
    JNE DBT_FACE
    MOV CL,C_BTN_HOT
DBT_FACE:
    XOR AH,AH
    DEC AX
    PUSH CX
    MOV CL,4
    SHL AX,CL                       ; 16 bytes per button
    POP CX
    CMP GAME_MODE,MODE_REPLAY
    JNE DBT_NORMAL
    CMP SANDBOX,0
    JNE DBT_NORMAL
    ADD AX,OFFSET RP_BUTTONS
    JMP SHORT DBT_TABLE
DBT_NORMAL:
    ADD AX,OFFSET BUTTONS
DBT_TABLE:
    MOV DI,AX
    MOV AX,[DI]
    MOV DX,[DI+2]
    MOV BX,[DI+4]
    MOV SI,[DI+6]
    INC DX
    DEC SI
    CALL FILL_RECT                  ; every row but the first and the last
    INC AX
    DEC BX
    MOV DX,[DI+2]
    CALL HLINE                      ; those two are a pixel shorter at each
    MOV DX,[DI+6]                   ; end: rounded corners
    CALL HLINE
    MOV AX,[DI+8]
    MOV DX,[DI+2]
    INC DX
    MOV CL,C_GOLD
    MOV SI,[DI+12]
    CALL DRAW_TEXT
    MOV AX,[DI+10]
    MOV CL,C_TEXT
    MOV SI,[DI+14]
    CMP DI,OFFSET BUTTONS+(BTN_SANDBOX-1)*16
    JNE DBT_LABEL
    CMP SANDBOX,0
    JE DBT_LABEL
    MOV SI,OFFSET TXT_LEAVE         ; the same button takes you out again
    MOV CL,C_TRY
DBT_LABEL:
    CALL DRAW_TEXT
    POP ES
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_BUTTON ENDP

; CF = 1 when the panel shows an endgame: level and result rows, no clocks.
PZ_PANEL PROC NEAR
    CMP GAME_MODE,MODE_PUZZLE
    JNE PZP_NO
    CMP SANDBOX,0
    JNE PZP_NO
    STC
    RET
PZP_NO:
    CLC
    RET
PZ_PANEL ENDP

; The two rows of an endgame: "<di> 4 <guan> <liang bu sha>" and either
; "<yi zou> 1/2 <bu>", "<chuang guan cheng gong>" or "<chuang guan shi bai>".
DRAW_PZ_ROWS PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    MOV DX,BLACK_Y
    CALL CLEAR_ROW
    MOV DX,RED_Y
    CALL CLEAR_ROW
    MOV DI,OFFSET PZ_ROW_TXT
    MOV BYTE PTR [DI],GLYPH_TAG+G_DI
    INC DI
    MOV AL,PZ_LEVEL
    XOR AH,AH
    CALL APPEND_NUM
    MOV BYTE PTR [DI],GLYPH_TAG+G_GUAN
    MOV BYTE PTR [DI+1],' '
    ADD DI,2
    MOV BL,PZ_LEVEL
    XOR BH,BH
    MOV AL,PZ_LIMITS[BX-1]
    MOV AH,GLYPH_TAG+G_LIANG        ; "two" of "mate in two"
    CMP AL,2
    JE DPZ_COUNT
    MOV AH,AL
    ADD AH,GLYPH_TAG+G_N1-1
DPZ_COUNT:
    MOV [DI],AH
    MOV BYTE PTR [DI+1],GLYPH_TAG+G_BU
    MOV BYTE PTR [DI+2],GLYPH_TAG+G_SHA
    MOV BYTE PTR [DI+3],0
    MOV DX,BLACK_Y
    MOV CL,C_TEXT
    MOV SI,OFFSET PZ_ROW_TXT
    CALL CENTRE_TEXT
    MOV DX,RED_Y
    CALL PZ_STATE
    MOV CL,C_GOLD
    MOV SI,OFFSET TXT_PZ_WON
    CMP AL,1
    JE DPZ_SHOW
    MOV CL,C_CHECK
    MOV SI,OFFSET TXT_PZ_FAIL
    CMP AL,2
    JE DPZ_SHOW
    MOV DI,OFFSET PZ_ROW_TXT
    MOV BYTE PTR [DI],GLYPH_TAG+G_YI_D
    MOV BYTE PTR [DI+1],GLYPH_TAG+G_ZOU
    MOV BYTE PTR [DI+2],' '
    ADD DI,3
    CALL PZ_MOVES
    CALL APPEND_NUM
    MOV BYTE PTR [DI],'/'
    INC DI
    MOV BL,PZ_LEVEL
    XOR BH,BH
    MOV AL,PZ_LIMITS[BX-1]
    XOR AH,AH
    CALL APPEND_NUM
    MOV BYTE PTR [DI],' '
    MOV BYTE PTR [DI+1],GLYPH_TAG+G_BU
    MOV BYTE PTR [DI+2],0
    MOV CL,C_TEXT
    MOV SI,OFFSET PZ_ROW_TXT
DPZ_SHOW:
    CALL CENTRE_TEXT
    POP ES
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_PZ_ROWS ENDP

; Turn marker beside the side to move and the turn line ("computer
; thinking" on the computer's turn); after the game ends the turn line
; names the winner.
DRAW_TURN PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    CALL PZ_PANEL
    JC DTU_LINE                     ; endgame rows: no turn arrows there
    MOV AX,204
    MOV BX,213
    MOV CL,C_PANEL
    MOV DX,BLACK_Y
    MOV SI,BLACK_Y+15
    CALL FILL_RECT
    MOV DX,RED_Y
    MOV SI,RED_Y+15
    CALL FILL_RECT
DTU_LINE:
    MOV DX,TURN_Y
    CALL CLEAR_ROW
    CMP GAME_STATE,ST_MATE
    JAE DTU_OVER
    MOV DX,RED_Y
    CMP SIDE,0
    JE DTU_MARK
    MOV DX,BLACK_Y
DTU_MARK:
    CALL PZ_PANEL
    JC DTU_NO_MARK
    MOV AX,205
    MOV CL,C_GOLD
    MOV SI,OFFSET TXT_ARROW
    CALL DRAW_TEXT
DTU_NO_MARK:
    MOV DX,TURN_Y
    MOV CL,C_RTEXT
    MOV SI,OFFSET TXT_RTURN
    CMP SIDE,0
    JE DTU_TEXT
    MOV CL,C_TEXT
    MOV SI,OFFSET TXT_BTURN
DTU_TEXT:
    CALL IS_AI_TURN
    JNC DTU_FAILED
    MOV SI,OFFSET TXT_THINK         ; in the colour of the computer's side
DTU_FAILED:
    PUSH AX
    CALL PZ_STATE
    CMP AL,2
    POP AX
    JNE DTU_SHOW
    MOV CL,C_GOLD                   ; endgame failed: R tries again
    MOV SI,OFFSET TXT_RETRY
DTU_SHOW:
    CALL CENTRE_TEXT
    JMP SHORT DTU_DONE
DTU_OVER:
    MOV DX,TURN_Y                   ; the side to move has lost
    MOV CL,C_GOLD
    MOV SI,OFFSET TXT_BWIN
    CMP GAME_STATE,ST_RED_LONG
    JE DTU_WIN
    CMP GAME_STATE,ST_BLK_LONG
    JE DTU_RED
    CMP SIDE,0
    JE DTU_WIN
DTU_RED:
    MOV SI,OFFSET TXT_RWIN
DTU_WIN:
    CALL CENTRE_TEXT
DTU_DONE:
    POP ES
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_TURN ENDP

; Move number and Chinese notation of the last move.
DRAW_NOTE PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH DI
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    MOV DX,NOTE_Y
    CALL CLEAR_ROW
    CMP PLY,0
    JE DN_DONE
    CMP NOTE_TXT,0
    JE DN_DONE
    MOV AX,PLY
    INC AX
    SHR AX,1                        ; move number of the last move
    MOV DI,OFFSET NUM_TXT
    CALL FORMAT_NUM
    MOV AX,212
    MOV CL,C_DIM
    MOV SI,OFFSET NUM_TXT
    CALL DRAW_TEXT
    MOV CL,C_RTEXT                  ; colour of the side that moved
    CMP SIDE,0
    JNE DN_COLOUR
    MOV CL,C_TEXT
DN_COLOUR:
    MOV AX,244
    MOV SI,OFFSET NOTE_TXT
    CALL DRAW_TEXT
DN_DONE:
    POP ES
    POP DI
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_NOTE ENDP

; AX = number -> DI: decimal digits, '.', zero byte
FORMAT_NUM PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DI
    MOV BX,10
    XOR CX,CX
FMT_DIVIDE:
    XOR DX,DX
    DIV BX
    PUSH DX
    INC CX
    OR AX,AX
    JNZ FMT_DIVIDE
FMT_DIGIT:
    POP AX
    ADD AL,'0'
    MOV [DI],AL
    INC DI
    LOOP FMT_DIGIT
    MOV BYTE PTR [DI],'.'
    MOV BYTE PTR [DI+1],0
    POP DI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
FORMAT_NUM ENDP

; Check / checkmate / stalemate, or the new-game confirmation prompt.
DRAW_STATUS PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH ES
    MOV AX,VGA_SEG
    MOV ES,AX
    MOV DX,STAT_Y
    CALL CLEAR_ROW
    CMP CONFIRM_NEW,0
    JE DST_STATE
    MOV CL,C_GOLD
    MOV SI,OFFSET TXT_CONFIRM
    JMP SHORT DST_SHOW
DST_STATE:
    MOV AL,GAME_STATE
    MOV CL,C_CHECK
    MOV SI,OFFSET TXT_CHECK
    CMP AL,ST_CHECK
    JE DST_SHOW
    MOV SI,OFFSET TXT_MATE
    CMP AL,ST_MATE
    JE DST_SHOW
    MOV SI,OFFSET TXT_STALE
    CMP AL,ST_STALE
    JE DST_SHOW
    MOV SI,OFFSET TXT_LONG
    CMP AL,ST_RED_LONG
    JAE DST_SHOW
    CMP SANDBOX,0
    JE DST_DONE
    CALL TRY_TEXT                   ; sandbox, nothing else to say: moves tried
    MOV CL,C_TRY
DST_SHOW:
    CALL CENTRE_TEXT
DST_DONE:
    POP ES
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_STATUS ENDP

; SI -> TRY_TXT, made "<shi zou> N <bu>": the trial moves on the board.
TRY_TEXT PROC NEAR
    PUSH AX
    PUSH DI
    MOV AX,PLY
    SUB AX,SB_START
    MOV DI,OFFSET TRY_TXT+3
    CALL FORMAT_NUM                 ; digits, '.', zero
TRT_FIND:
    CMP BYTE PTR [DI],'.'
    JE TRT_END
    INC DI
    JMP TRT_FIND
TRT_END:
    MOV BYTE PTR [DI],' '
    MOV BYTE PTR [DI+1],GLYPH_TAG+G_BU
    MOV BYTE PTR [DI+2],0
    MOV SI,OFFSET TRY_TXT
    POP DI
    POP AX
    RET
TRY_TEXT ENDP

; AL = 0 Red, 1 Black.  Shows that clock as mm:ss when its second changed.
DRAW_CLOCK PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH SI
    PUSH ES
    MOV CX,VGA_SEG
    MOV ES,CX
    XOR AH,AH
    MOV BX,AX
    SHL BX,1
    MOV AX,CLOCK[BX]
    MOV CX,10
    MUL CX                          ; DX:AX = ticks * 10
    MOV CX,182
    DIV CX                          ; AX = seconds (18.2 ticks a second)
    CMP AX,SHOWN_SEC[BX]
    JE DCK_DONE
    MOV SHOWN_SEC[BX],AX
    CALL MOUSE_HIDE                 ; once a second, from the timer
    XOR DX,DX
    MOV CX,60
    DIV CX                          ; AX = minutes, DX = seconds
    CMP AX,99
    JBE DCK_MINUTES
    MOV AX,99
DCK_MINUTES:
    MOV CL,10
    DIV CL
    ADD AX,3030H
    MOV CLOCK_TXT,AL
    MOV CLOCK_TXT+1,AH
    MOV AX,DX
    DIV CL
    ADD AX,3030H
    MOV CLOCK_TXT+3,AL
    MOV CLOCK_TXT+4,AH
    MOV DX,RED_Y
    OR BX,BX
    JZ DCK_ROW
    MOV DX,BLACK_Y
DCK_ROW:
    MOV AX,CLOCK_X
    MOV BX,CLOCK_X+39
    MOV SI,DX
    ADD SI,15
    MOV CL,C_PANEL
    CALL FILL_RECT
    MOV CL,C_TEXT
    MOV SI,OFFSET CLOCK_TXT
    CALL DRAW_TEXT
    CALL MOUSE_SHOW
DCK_DONE:
    POP ES
    POP SI
    POP DX
    POP CX
    POP BX
    POP AX
    RET
DRAW_CLOCK ENDP

DRAW_CLOCKS PROC NEAR
IFDEF NOVIDEO
    RET
ENDIF
    PUSH AX
    MOV SHOWN_SEC,0FFFFH
    MOV SHOWN_SEC+2,0FFFFH
    MOV AL,0
    CALL DRAW_CLOCK
    MOV AL,1
    CALL DRAW_CLOCK
    POP AX
    RET
DRAW_CLOCKS ENDP

RESSEG ENDS
    END
