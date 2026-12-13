@echo off
rem TechKnife - lanceur Windows (double-clic, invite de commandes ou cle USB).
rem Lance Launch.ps1 avec Windows PowerShell 5.1, sans profil ;
rem la strategie d execution n est assouplie que pour ce processus (aucun changement sur la machine).
setlocal
set "TK_DOSSIER=%~dp0"
set "TK_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
"%TK_PS%" -NoProfile -ExecutionPolicy Bypass -File "%TK_DOSSIER%Launch.ps1" %*
set "TK_CODE=%ERRORLEVEL%"
rem Pause seulement si lance par double-clic (sans argument) pour laisser lire l ecran.
if not "%~1"=="" goto fin
setlocal EnableDelayedExpansion
echo(!CMDCMDLINE! | "%SystemRoot%\System32\findstr.exe" /i /l /c:"%~nx0" >nul
if not errorlevel 1 pause
endlocal
:fin
exit /b %TK_CODE%
