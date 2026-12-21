@echo off
setlocal
set "GUARD_RESTORE=%~dp0Restore.ps1"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "$p=Start-Process -Verb RunAs -FilePath ($PSHOME+'\powershell.exe') -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File '+[char]34+$env:GUARD_RESTORE+[char]34) -PassThru -Wait; exit $p.ExitCode"
if errorlevel 1 pause
