; BIOS keyboard echo. Either Shift ends the program, even without a character.
; 8086 instructions; keyboard INT 16h, display INT 10h; no INT 21h.
STACKSEG SEGMENT PARA STACK 'STACK'
    DB 256 DUP (?)
STACKSEG ENDS
DATASEG SEGMENT PARA PUBLIC 'DATA'
    PROMPT DB 'BIOS keyboard: type characters; either Shift exits.',13,10,0
    GOODBYE DB 13,10,'Shift pressed. Bye!',13,10,0
DATASEG ENDS
CODESEG SEGMENT PARA PUBLIC 'CODE'
    ASSUME CS:CODESEG,DS:DATASEG,SS:STACKSEG
    PUBLIC START,POLL_KEY,SHIFT_CHECKED,KEY_CHECKED,KEY_READ,ECHO_DONE
    PUBLIC FINISH,EXIT_RETF,ECHO_CHAR,PUT_CHAR
START:
    ; DOS starts an EXE with DS = PSP. Keep PSP:0000 as a far return address.
    PUSH DS
    XOR AX,AX
    PUSH AX
    MOV AX,DATASEG
    MOV DS,AX
    MOV AX,0003H
    INT 10H
    MOV SI,OFFSET PROMPT
    CALL PUT_STRING
POLL_KEY:
    MOV AH,02H
    INT 16H
SHIFT_CHECKED:
    TEST AL,03H               ; bit 0 = right Shift, bit 1 = left Shift
    JNZ FINISH
    MOV AH,01H
    INT 16H                  ; nonblocking peek, ZF = 1 if buffer empty
KEY_CHECKED:
    JZ POLL_KEY
    XOR AH,AH
    INT 16H                  ; consume the available key: AH scan, AL ASCII
KEY_READ:
    PUSH AX                  ; shift-status call overwrites AL
    MOV AH,02H
    INT 16H
    TEST AL,03H
    POP AX                   ; POP leaves ZF intact
    JNZ FINISH
    CALL ECHO_CHAR
ECHO_DONE:
    JMP SHORT POLL_KEY
FINISH:
    MOV SI,OFFSET GOODBYE
    CALL PUT_STRING
EXIT_RETF:
    RETF                     ; PSP:0000 contains INT 20h (DOS termination)

; AL ASCII. AH scan code is available to the caller at KEY_READ.
; Printable characters echo; Enter -> CR/LF; BS erases within current line.
; AL=0 function/cursor keys and other control characters produce no output.
ECHO_CHAR PROC NEAR
    PUSH AX
    PUSH BX
    PUSH CX
    PUSH DX
    CMP AL,13
    JE ECHO_ENTER
    CMP AL,8
    JE ECHO_BACK
    CMP AL,20H
    JB ECHO_END
    CALL PUT_CHAR
    JMP SHORT ECHO_END
ECHO_ENTER:
    CALL PUT_CHAR
    MOV AL,10
    CALL PUT_CHAR
    JMP SHORT ECHO_END
ECHO_BACK:
    MOV AH,03H
    XOR BH,BH
    INT 10H
    OR DL,DL
    JZ ECHO_END
    MOV AL,8
    CALL PUT_CHAR
    MOV AL,' '
    CALL PUT_CHAR
    MOV AL,8
    CALL PUT_CHAR
ECHO_END:
    POP DX
    POP CX
    POP BX
    POP AX
    RET
ECHO_CHAR ENDP

; DS:SI points to a zero-terminated string; preserves AX and SI.
PUT_STRING PROC NEAR
    PUSH AX
    PUSH SI
STRING_NEXT:
    MOV AL,[SI]
    INC SI
    OR AL,AL
    JZ STRING_END
    CALL PUT_CHAR
    JMP SHORT STRING_NEXT
STRING_END:
    POP SI
    POP AX
    RET
PUT_STRING ENDP

; AL character, BIOS teletype on text page 0. Protect BP against BIOS scrolling.
PUT_CHAR PROC NEAR
    PUSH AX
    PUSH BX
    PUSH BP
    MOV AH,0EH
    MOV BX,0007H
    INT 10H
    POP BP
    POP BX
    POP AX
    RET
PUT_CHAR ENDP
CODESEG ENDS
END START
