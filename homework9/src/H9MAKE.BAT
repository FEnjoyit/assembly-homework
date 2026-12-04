@echo off
rem Run with Open Watcom C16 configured (WATCOM, INCLUDE, PATH).
wcl -0 -ms -bt=dos -l=dos -od -d2 -s -k2048 -w=4 -we -fe=H9INTO.EXE -fo=H9INTO.OBJ -fm=H9INTO.MAP H9INTO.C
if errorlevel 1 goto fail
wdis -s=H9INTO.C -l=H9INTO.TXT H9INTO.OBJ
goto end
:fail
echo Build failed.
:end
