@echo off
rem Starts the human game on Windows. Usage: play.bat [safe_pressure or near_miss]
rem With no argument, the game runs with no director (the baseline).
rem With a director, the debug HUD shows the lever values.
rem Godot: set GODOT_BIN, or put Godot_v4.6.3-stable_win64.exe in the folder
rem that contains the project folder.
setlocal
cd /d "%~dp0.."
if not defined GODOT_BIN set "GODOT_BIN=%CD%\..\Godot_v4.6.3-stable_win64.exe"
if exist "%GODOT_BIN%" goto run
echo Godot was not found at "%GODOT_BIN%".
echo Set GODOT_BIN to the full path of Godot_v4.6.3-stable_win64.exe.
pause
exit /b 1

:run
set "DIRECTOR="
if not "%~1"=="" set "DIRECTOR=-- --director=%~1 --debug-hud"
"%GODOT_BIN%" --path . res://scenes/game.tscn %DIRECTOR%
