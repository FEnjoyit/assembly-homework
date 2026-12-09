; MINI15.ASM - test helper.  Same behaviour as MINIKEY (F12 switches
; "swallow every key" on and off), but keys are intercepted through the
; BIOS keyboard intercept INT 15H AH=4FH instead of reading port 60H in
; an INT 09H handler: the BIOS reads the scan code once and passes it in
; AL; returning CF = 0 tells the BIOS to ignore the key.  MINI15 /U removes it.
CODE SEGMENT PARA PUBLIC 'CODE'
    ASSUME CS:CODE
OLD15       DD 0
SWALLOW     DB 0
NEW15 PROC FAR
    CMP AH,4FH
    JNE N15_CHAIN
    CMP AL,58H                      ; F12 press toggles
    JNE N15_TEST
    XOR CS:SWALLOW,1
    JMP SHORT N15_EAT
N15_TEST:
    CMP CS:SWALLOW,0
    JNE N15_EAT
N15_CHAIN:
    JMP DWORD PTR CS:OLD15
N15_EAT:
    CLC                             ; CF = 0: the BIOS drops this scan code
    RETF 2
NEW15 ENDP
RES_END     LABEL BYTE

START:
    MOV AL,ES:[82H]
    AND AL,0DFH
    CMP AL,'U'
    JE REMOVE
    MOV AX,3515H
    INT 21H
    MOV WORD PTR CS:OLD15,BX
    MOV WORD PTR CS:OLD15+2,ES
    PUSH CS
    POP DS
    MOV DX,OFFSET NEW15
    MOV AX,2515H
    INT 21H
    MOV DX,OFFSET RES_END
    ADD DX,15
    MOV CL,4
    SHR DX,CL
    ADD DX,10H
    MOV AX,3100H
    INT 21H
REMOVE:
    MOV AX,3515H
    INT 21H
    PUSH DS
    LDS DX,ES:OLD15
    MOV AX,2515H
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
