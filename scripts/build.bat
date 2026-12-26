@echo off
rem Builds the core with Vivado. Arguments NAME=value set generics of the top level;
rem quote them, because cmd splits at "=":   scripts\build.bat "G_X0=162"
rem Set VIVADO to the full path of vivado.bat to use a certain installation.
rem SPDX-License-Identifier: GPL-3.0-or-later
setlocal
cd /d "%~dp0.."

if defined VIVADO goto run
rem the last match in name order is the newest version
for %%R in ("C:\Xilinx" "C:\AMDDesignTools" "F:\AMD") do call :search %%R
if defined VIVADO goto run
echo Vivado not found. Set VIVADO to the path of vivado.bat.
exit /b 1

:run
echo Using "%VIVADO%"
if not exist build mkdir build
set "TCLARGS="
if not "%~1"=="" set "TCLARGS=-tclargs %*"
call "%VIVADO%" -mode batch -notrace -source scripts/build.tcl -log build/vivado.log -journal build/vivado.jou %TCLARGS%
exit /b %ERRORLEVEL%

:search
if not exist "%~1\" exit /b 0
for /f "delims=" %%V in ('dir /b /ad /on "%~1"') do (
  if exist "%~1\%%V\Vivado\bin\vivado.bat" set "VIVADO=%~1\%%V\Vivado\bin\vivado.bat"
)
for /f "delims=" %%V in ('dir /b /ad /on "%~1\Vivado" 2^>nul') do (
  if exist "%~1\Vivado\%%V\bin\vivado.bat" set "VIVADO=%~1\Vivado\%%V\bin\vivado.bat"
)
exit /b 0
