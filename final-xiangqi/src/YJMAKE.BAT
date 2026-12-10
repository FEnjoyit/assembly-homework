@echo off
masm YJMAIN.ASM,YJMAIN.OBJ,YJMAIN.LST;
if errorlevel 1 goto fail
masm YJKEY.ASM,YJKEY.OBJ,YJKEY.LST;
if errorlevel 1 goto fail
masm YJMOUSE.ASM,YJMOUSE.OBJ,YJMOUSE.LST;
if errorlevel 1 goto fail
masm YJMENU.ASM,YJMENU.OBJ,YJMENU.LST;
if errorlevel 1 goto fail
masm YJRULE.ASM,YJRULE.OBJ,YJRULE.LST;
if errorlevel 1 goto fail
masm YJAI.ASM,YJAI.OBJ,YJAI.LST;
if errorlevel 1 goto fail
masm YJDRAW.ASM,YJDRAW.OBJ,YJDRAW.LST;
if errorlevel 1 goto fail
masm YJFONT.ASM,YJFONT.OBJ,YJFONT.LST;
if errorlevel 1 goto fail
link YJMAIN+YJKEY+YJMOUSE+YJMENU+YJRULE+YJAI+YJDRAW+YJFONT,YIJIAN.EXE,YIJIAN.MAP /MAP;
if errorlevel 1 goto fail
echo Build completed: YIJIAN.EXE
goto end
:fail
echo Build failed. Read the diagnostics above.
:end
