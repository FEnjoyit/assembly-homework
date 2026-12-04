; Unsigned 32-bit / 16-bit division without a 16-bit quotient overflow.
CODESEG SEGMENT PARA PUBLIC 'CODE'
    ASSUME CS:CODESEG
    PUBLIC DIV32,DIV_HIGH,DIV_LOW,DIV_RETURN
; Input DX:AX = dividend, BX = divisor.
; Output DX:AX = quotient, CX = remainder, CF=0.
; If BX=0: CF=1, input registers unchanged. SI and DI are preserved.
DIV32 PROC NEAR
    PUSH SI
    PUSH DI
    OR BX,BX
    JZ DIV_ZERO
    MOV SI,AX
    MOV AX,DX
    XOR DX,DX
DIV_HIGH:
    DIV BX
    MOV DI,AX
    MOV AX,SI
DIV_LOW:
    DIV BX
    MOV CX,DX
    MOV DX,DI
    POP DI
    POP SI
    CLC
DIV_RETURN:
    RET
DIV_ZERO:
    POP DI
    POP SI
    STC
    RET
DIV32 ENDP
CODESEG ENDS
END
