@echo off
REM Debug configuration wrapper around fdo_cmake.bat
call "%~dp0fdo_cmake.bat" -configuration Debug %*
exit /B %errorlevel%
