@echo off
if not exist tercomp.img (
    echo tercomp.img not found. Compiling first...
    python build.py
)
echo ===================================================
echo             TERCOMP CLI EMULATOR LAUNCHER          
echo ===================================================
echo.
echo Select Emulator Mode:
echo [1] Normal Mode (run continuously)
echo [2] Debugger Mode (step-by-step instruction tracing)
echo.
choice /c 12 /n /m "Choose mode [1-2]: "
if errorlevel 2 goto debug
if errorlevel 1 goto normal

:normal
echo Launching local CLI emulator...
python emu.py tercomp.img
goto end

:debug
echo Launching local CLI emulator in Debugger Mode...
python emu.py tercomp.img --debug
goto end

:end
echo.
echo Emulator exited.
pause
