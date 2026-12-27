@echo off
REM Release configuration wrapper around mapguide_cmake.bat
call "%~dp0mapguide_cmake.bat" -configuration Release %*
exit /B %errorlevel%
