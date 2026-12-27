@echo off
REM Release configuration wrapper around fdo_cmake.bat
call "%~dp0fdo_cmake.bat" -configuration Release %*
exit /B %errorlevel%
