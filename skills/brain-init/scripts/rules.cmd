@echo off
rem Runs the bash script of the same name (skills.sh next to skills.cmd) with Git Bash, from cmd or PowerShell.
rem It never uses the bash.exe of WSL, which C:\Windows\System32 puts first on the PATH.
setlocal
set "GITBASH="
if exist "%ProgramFiles%\Git\bin\bash.exe" set "GITBASH=%ProgramFiles%\Git\bin\bash.exe"
if not defined GITBASH if exist "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" set "GITBASH=%LOCALAPPDATA%\Programs\Git\bin\bash.exe"
if not defined GITBASH for /f "delims=" %%G in ('where git.exe 2^>nul') do if not defined GITBASH if exist "%%~dpG..\bin\bash.exe" set "GITBASH=%%~dpG..\bin\bash.exe"
if not defined GITBASH (
  echo Git Bash was not found. Install Git for Windows: winget install Git.Git 1>&2
  exit /b 4
)
"%GITBASH%" "%~dpn0.sh" %*
exit /b %ERRORLEVEL%
