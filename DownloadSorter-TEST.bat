@echo off
REM One-shot test: run a single sorting pass and print the result.
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0DownloadSorter.ps1" -SortNow
pause
