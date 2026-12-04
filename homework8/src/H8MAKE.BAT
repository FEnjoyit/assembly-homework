@echo off
masm H8MAIN.ASM,H8MAIN.OBJ,H8MAIN.LST;
if errorlevel 1 goto fail
masm H8DATA.ASM,H8DATA.OBJ,H8DATA.LST;
if errorlevel 1 goto fail
masm H8BUILD.ASM,H8BUILD.OBJ,H8BUILD.LST;
if errorlevel 1 goto fail
masm H8OUT.ASM,H8OUT.OBJ,H8OUT.LST;
if errorlevel 1 goto fail
masm H8MATH.ASM,H8MATH.OBJ,H8MATH.LST;
if errorlevel 1 goto fail
link H8MAIN+H8DATA+H8BUILD+H8OUT+H8MATH,H8PAY.EXE,H8PAY.MAP /MAP;
if errorlevel 1 goto fail
echo Build completed: H8PAY.EXE
goto end
:fail
echo Build failed. Read the diagnostics above.
:end
