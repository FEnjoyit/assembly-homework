@echo off
masm C2BIOS.ASM,C2BIOS.OBJ,C2BIOS.LST;
if errorlevel 1 goto fail
link C2BIOS.OBJ,C2BIOS.EXE,C2BIOS.MAP /MAP;
if errorlevel 1 goto fail
echo Build complete: C2BIOS.EXE
goto end
:fail
echo Build failed.
:end
