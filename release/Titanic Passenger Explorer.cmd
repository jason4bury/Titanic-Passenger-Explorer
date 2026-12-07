@echo off
rem Titanic Passenger Explorer - double-click to start it.
rem Each time, this makes (or refreshes) the Titanic Passenger Explorer shortcut in this folder and in the Start menu,
rem then starts Titanic Passenger Explorer from it. After the first run you can use the shortcut, the Start menu or
rem a pinned taskbar button instead: they start Titanic Passenger Explorer without a console window.
rem The execution-policy bypass applies to Titanic Passenger Explorer's own run only; no Windows settings are changed.
rem If Titanic Passenger Explorer doesn't open, run   "Titanic Passenger Explorer.cmd" debug   to start it in this window and see any errors.
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if /i "%~1"=="debug" (
    "%PS%" -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Titanic-Passenger-Explorer.ps1"
    pause
    exit /b
)
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0New-TitanicPassengerExplorerShortcut.ps1" -Launch
if errorlevel 1 pause
