@echo off
masm H7MAIN.ASM,H7MAIN.OBJ,H7MAIN.LST;
if errorlevel 1 goto fail
masm H7DATA.ASM,H7DATA.OBJ,H7DATA.LST;
if errorlevel 1 goto fail
masm H7INPUT.ASM,H7INPUT.OBJ,H7INPUT.LST;
if errorlevel 1 goto fail
masm H7OUT.ASM,H7OUT.OBJ,H7OUT.LST;
if errorlevel 1 goto fail
masm H7CALC.ASM,H7CALC.OBJ,H7CALC.LST;
if errorlevel 1 goto fail
link H7MAIN+H7DATA+H7INPUT+H7OUT+H7CALC,H7CAL.EXE,H7CAL.MAP /MAP;
if errorlevel 1 goto fail
echo Build completed: H7CAL.EXE
goto end
:fail
echo Build failed. Read the diagnostics above.
:end
