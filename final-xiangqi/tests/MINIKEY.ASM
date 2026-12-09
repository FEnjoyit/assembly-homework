; MINIKEY.ASM - test helper.  The smallest resident program that takes
; keys away from DOS the way YIJIAN does: F12 switches "swallow every key"
; on and off; swallowed keys still go through the old INT 09H (so the
; keyboard and the 8259 are acknowledged) and are then removed from the
; BIOS buffer.  No stack switch, no timer, no screen.  MINIKEY /U removes it.
CODE SEGMENT PARA PUBLIC 'CODE'
    ASSUME CS:CODE
OLD9        DD 0
SWALLOW     DB 0
NEW9 PROC FAR
    PUSH AX
    IN AL,60H
    CMP AL,58H                      ; F12 press toggles
    JNE N9_TEST
    XOR CS:SWALLOW,1
    JMP SHORT N9_DROP
N9_TEST:
    CMP CS:SWALLOW,0
    JNE N9_DROP
    POP AX
    JMP DWORD PTR CS:OLD9
N9_DROP:
    PUSH BX
    PUSH ES
    MOV BX,40H
    MOV ES,BX
    MOV BX,ES:[1CH]
    PUSHF
    CALL DWORD PTR CS:OLD9
    MOV ES:[1CH],BX
    POP ES
    POP BX
    POP AX
    IRET
NEW9 ENDP
RES_END     LABEL BYTE

START:
    MOV AL,ES:[82H]                 ; "/U" removes an installed copy
    AND AL,0DFH
    CMP AL,'U'
    JE REMOVE
    MOV AX,3509H
    INT 21H
    MOV WORD PTR CS:OLD9,BX
    MOV WORD PTR CS:OLD9+2,ES
    PUSH CS
    POP DS
    MOV DX,OFFSET NEW9
    MOV AX,2509H
    INT 21H
    MOV DX,OFFSET RES_END
    ADD DX,15
    MOV CL,4
    SHR DX,CL
    ADD DX,10H
    MOV AX,3100H
    INT 21H
REMOVE:
    MOV AX,3509H
    INT 21H                         ; ES = installed copy (assumed on top)
    PUSH DS
    LDS DX,ES:OLD9
    MOV AX,2509H
    INT 21H
    POP DS
    MOV AX,ES
    SUB AX,10H
    MOV ES,AX
    MOV AH,49H
    INT 21H
    MOV AX,4C00H
    INT 21H
CODE ENDS

STK SEGMENT PARA STACK 'STACK'
    DW 64 DUP(?)
STK ENDS
    END START
