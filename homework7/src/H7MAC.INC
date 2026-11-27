; Common macros: expanded by MASM, not linked as procedures.
EXIT_DOS MACRO status
    MOV AX,4C00H+status
    INT 21H
ENDM

READ_LINE MACRO buffer
    MOV BYTE PTR buffer[1],0
    LEA DX,buffer
    MOV AH,0AH
    INT 21H
ENDM

; Preserve the caller's CX/DX; every expansion gets unique branch labels.
PAD_SPACES MACRO amount
    LOCAL PAD_LOOP,PAD_DONE
    PUSH CX
    PUSH DX
    MOV CX,amount
    JCXZ PAD_DONE
PAD_LOOP:
    MOV DL,' '
    CALL PRINT_CHAR
    LOOP PAD_LOOP
PAD_DONE:
    POP DX
    POP CX
ENDM
