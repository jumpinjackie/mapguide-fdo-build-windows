@echo off
REM Debug configuration wrapper around mapguide_cmake.bat
call "%~dp0mapguide_cmake.bat" -configuration Debug %*
exit /B %errorlevel%
