; TWAIT.ASM - test helper.  TWAIT n waits n timer ticks (about 55 ms
; each) by watching the BIOS tick counter, without reading the keyboard.
; TWAIT n F also empties the BIOS keyboard buffer afterwards.
; If the tick counter stops moving for about 4 million polls, TWAIT prints
; the 8259 registers and the INT 08H/09H/1CH vectors and exits with code 3,
; so that a stalled timer shows up in the test log instead of hanging.
CODE SEGMENT PARA PUBLIC 'CODE'
    ASSUME CS:CODE,DS:CODE
LAST_TICK   DW 0
STALL_LO    DW 0
STALL_HI    DW 0
MSG_START   DB 'TWAIT start',13,10,'$'
MSG_STALL   DB 'STALL$'
MSG_ISR     DB ' ISR=$'
MSG_IRR     DB ' IRR=$'
MSG_IMR     DB ' IMR=$'
MSG_TICK    DB ' TICK=$'
MSG_V08     DB ' INT08=$'
MSG_V09     DB ' INT09=$'
MSG_V1C     DB ' INT1C=$'
MSG_CRLF    DB 13,10,'$'
START:
    MOV AX,CODE
    MOV DS,AX
    MOV DX,OFFSET MSG_START
    MOV AH,09H
    INT 21H
    MOV SI,81H                      ; ES = PSP: command tail
    XOR CX,CX                       ; ticks to wait
    XOR BL,BL                       ; 1 = flush the keyboard buffer
PARSE:
    MOV AL,ES:[SI]
    INC SI
    CMP AL,13
    JE PARSED
    CMP AL,'F'
    JE SET_FLUSH
    CMP AL,'f'
    JE SET_FLUSH
    CMP AL,'0'
    JB PARSE
    CMP AL,'9'
    JA PARSE
    SUB AL,'0'
    XOR AH,AH
    PUSH AX
    MOV AX,CX
    MOV DX,10
    MUL DX
    POP DX
    ADD AX,DX
    MOV CX,AX
    JMP PARSE
SET_FLUSH:
    MOV BL,1
    JMP PARSE
PARSED:
    MOV AX,40H
    MOV ES,AX
    MOV DX,ES:[6CH]                 ; low word of the BIOS tick count
    MOV LAST_TICK,DX
WAIT_TICK:
    STI
    MOV AX,ES:[6CH]
    CMP AX,LAST_TICK
    JE NO_CHANGE
    MOV LAST_TICK,AX
    MOV STALL_LO,0
    MOV STALL_HI,0
    JMP SHORT COMPARE
NO_CHANGE:
    ADD STALL_LO,1
    ADC STALL_HI,0
    CMP STALL_HI,64                 ; 64 * 65536 polls without a tick
    JAE STALLED
COMPARE:
    SUB AX,DX
    CMP AX,CX
    JB WAIT_TICK
    OR BL,BL
    JZ DONE
FLUSH:
    MOV AH,01H
    INT 16H
    JZ DONE
    MOV AH,00H
    INT 16H
    JMP FLUSH
DONE:
    MOV AX,4C00H
    INT 21H

STALLED:
    MOV DX,OFFSET MSG_STALL
    CALL SAY
    MOV DX,OFFSET MSG_ISR
    CALL SAY
    MOV AL,0BH                      ; OCW3: read the in-service register
    OUT 20H,AL
    IN AL,20H
    CALL HEX2
    MOV DX,OFFSET MSG_IRR
    CALL SAY
    MOV AL,0AH                      ; OCW3: read the request register
    OUT 20H,AL
    IN AL,20H
    CALL HEX2
    MOV DX,OFFSET MSG_IMR
    CALL SAY
    IN AL,21H
    CALL HEX2
    MOV DX,OFFSET MSG_TICK
    CALL SAY
    MOV AX,ES:[6CH]
    CALL HEX4
    XOR AX,AX
    MOV ES,AX
    MOV DX,OFFSET MSG_V08
    CALL SAY
    MOV SI,08H*4
    CALL VECTOR
    MOV DX,OFFSET MSG_V09
    CALL SAY
    MOV SI,09H*4
    CALL VECTOR
    MOV DX,OFFSET MSG_V1C
    CALL SAY
    MOV SI,1CH*4
    CALL VECTOR
    MOV DX,OFFSET MSG_CRLF
    CALL SAY
    MOV AX,4C03H
    INT 21H

SAY PROC NEAR
    MOV AH,09H
    INT 21H
    RET
SAY ENDP

VECTOR PROC NEAR                    ; ES:SI -> vector, printed as ssss:oooo
    MOV AX,ES:[SI+2]
    CALL HEX4
    MOV DL,':'
    MOV AH,02H
    INT 21H
    MOV AX,ES:[SI]
    CALL HEX4
    RET
VECTOR ENDP

HEX4 PROC NEAR                      ; AX
    PUSH AX
    MOV AL,AH
    CALL HEX2
    POP AX
    CALL HEX2
    RET
HEX4 ENDP

HEX2 PROC NEAR                      ; AL
    PUSH AX
    PUSH CX
    MOV AH,AL
    MOV CL,4
    SHR AL,CL
    CALL HEX1
    MOV AL,AH
    AND AL,0FH
    CALL HEX1
    POP CX
    POP AX
    RET
HEX2 ENDP

HEX1 PROC NEAR
    PUSH AX
    PUSH DX
    ADD AL,'0'
    CMP AL,'9'
    JBE H1_OUT
    ADD AL,7
H1_OUT:
    MOV DL,AL
    MOV AH,02H
    INT 21H
    POP DX
    POP AX
    RET
HEX1 ENDP
CODE ENDS

STK SEGMENT PARA STACK 'STACK'
    DW 128 DUP(?)
STK ENDS
    END START
