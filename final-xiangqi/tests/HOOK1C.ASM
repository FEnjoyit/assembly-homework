; HOOK1C.ASM - test helper.  Stays resident with an INT 1CH handler that
; only chains, so that YIJIAN /U finds INT 1CH no longer pointing at
; YIJIAN and must refuse to remove itself.
CODE SEGMENT PARA PUBLIC 'CODE'
    ASSUME CS:CODE
OLD1C       DD 0
NEW1C PROC FAR
    JMP DWORD PTR CS:OLD1C
NEW1C ENDP
RES_END     LABEL BYTE

START:
    MOV AX,351CH
    INT 21H
    MOV WORD PTR CS:OLD1C,BX
    MOV WORD PTR CS:OLD1C+2,ES
    PUSH CS
    POP DS
    MOV DX,OFFSET NEW1C
    MOV AX,251CH
    INT 21H
    MOV DX,OFFSET RES_END
    ADD DX,15
    MOV CL,4
    SHR DX,CL
    ADD DX,10H                      ; plus the PSP
    MOV AX,3100H
    INT 21H
CODE ENDS

STK SEGMENT PARA STACK 'STACK'
    DW 64 DUP(?)
STK ENDS
    END START
