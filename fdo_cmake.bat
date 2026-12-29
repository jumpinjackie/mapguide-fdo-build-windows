@echo off
setlocal EnableExtensions

REM Directory where this script resides (trailing backslash included)
set "SCRIPT_DIR=%~dp0"
set "FDO_SRC="
set "FDO_CMAKE_CONFIG=Release"
set "BUILD_DIR="
set "INSTALL_DIR="
set "FDO_CLEAN="
set "FDO_ONLY_CONFIGURE="
set "FDO_SKIP_INSTALL="
set "FDO_CMAKE_USES_VCPKG="
set "EXTRA_CONFIGURE_ARGS="

REM ===========================================================================
REM  CMake build wrapper for FDO on Windows (MSVC 2019 / v142).
REM
REM  With no arguments this configures, builds and installs the Release
REM  configuration through the fdo-rel CMake build into fdo-cmake-build\rel64
REM  and stages the FDO SDK into fdo-build\rel64\Fdo (the legacy layout
REM  consumed by mapguide_rel_setup.bat).
REM
REM  The Debug configuration uses the fdo-dbg tree and stages into
REM  fdo-build\dbg64\Fdo, which mapguide_dbg_setup.bat consumes.
REM
REM  By default the build uses the legacy prebuilt Thirdparty tree.  Pass
REM  -vcpkg to opt in to the vcpkg manifest third-party libraries instead
REM  (FDO_USE_VCPKG=ON with the vcpkg CMake toolchain).
REM
REM  Run "fdo_cmake.bat -h" for the available options. The legacy MSBuild
REM  wrappers (fdo_rel.bat / fdo_dbg.bat) are unchanged and remain available
REM  as the reference build.
REM ===========================================================================

:parse_args
if "%~1"=="" goto args_parsed
if /I "%~1"=="-h"                goto show_help
if /I "%~1"=="-help"             goto show_help
if /I "%~1"=="-?"                goto show_help
if /I "%~1"=="-c"                goto get_config
if /I "%~1"=="-config"           goto get_config
if /I "%~1"=="-configuration"    goto get_config
if /I "%~1"=="-b"                goto get_build_dir
if /I "%~1"=="-build"            goto get_build_dir
if /I "%~1"=="-o"                goto get_install_dir
if /I "%~1"=="-out"              goto get_install_dir
if /I "%~1"=="-clean"            goto set_clean
if /I "%~1"=="-only-configure"   goto set_only_configure
if /I "%~1"=="-no-install"       goto set_skip_install
if /I "%~1"=="-vcpkg"            goto set_vcpkg
REM Anything else is forwarded to the cmake configure step unchanged. Quote
REM arguments that contain '=' so cmd.exe does not split them, for example
REM "fdo_cmake.bat -DFDO_WITH_ALL_PROVIDERS=ON".
set "EXTRA_CONFIGURE_ARGS=%EXTRA_CONFIGURE_ARGS% %1"
shift
goto parse_args

REM cmd.exe splits an argument on '=', so "-c=Debug" arrives here as the two
REM parameters "-c" and "Debug", and both spellings end up on this path.
:get_config
if "%~2"=="" goto error_bad_config
set "FDO_CMAKE_CONFIG=%~2"
shift
shift
goto parse_args

:get_build_dir
if "%~2"=="" goto error_missing_build_dir
set "BUILD_DIR=%~2"
shift
shift
goto parse_args

:get_install_dir
if "%~2"=="" goto error_missing_install_dir
set "INSTALL_DIR=%~2"
shift
shift
goto parse_args

:set_clean
set "FDO_CLEAN=1"
shift
goto parse_args

:set_only_configure
set "FDO_ONLY_CONFIGURE=1"
shift
goto parse_args

:set_skip_install
set "FDO_SKIP_INSTALL=1"
shift
goto parse_args

:set_vcpkg
set "FDO_CMAKE_USES_VCPKG=1"
shift
goto parse_args

:args_parsed
if /I "%FDO_CMAKE_CONFIG%"=="Debug" goto config_debug
if /I "%FDO_CMAKE_CONFIG%"=="Release" goto config_release
goto error_bad_config

:config_debug
set "FDO_CMAKE_CONFIG=Debug"
set "FDO_SRC=%SCRIPT_DIR%fdo-dbg"
if not defined BUILD_DIR set "BUILD_DIR=%SCRIPT_DIR%fdo-cmake-build\dbg64"
if not defined INSTALL_DIR set "INSTALL_DIR=%SCRIPT_DIR%fdo-build\dbg64\Fdo"
set "PRESET_NAME=windows-debug"
goto config_ready

:config_release
set "FDO_CMAKE_CONFIG=Release"
set "FDO_SRC=%SCRIPT_DIR%fdo-rel"
if not defined BUILD_DIR set "BUILD_DIR=%SCRIPT_DIR%fdo-cmake-build\rel64"
if not defined INSTALL_DIR set "INSTALL_DIR=%SCRIPT_DIR%fdo-build\rel64\Fdo"
set "PRESET_NAME=windows-release"
goto config_ready

:config_ready
if not exist "%FDO_SRC%\CMakeLists.txt" goto error_no_fdo_src
if not exist "%FDO_SRC%\CMakePresets.json" goto error_no_fdo_src
if not exist "%FDO_SRC%\Thirdparty" goto error_no_thirdparty
if defined FDO_CMAKE_USES_VCPKG (
    if not exist "%FDO_SRC%\vcpkg.json" goto error_no_vcpkg_support
    if not exist "%FDO_SRC%\cmake\toolchains\vcpkg.cmake" goto error_no_vcpkg_support
)

REM Locate Visual Studio and its generator. vswhere reports the installed
REM major version, which selects the matching Visual Studio generator name.
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
set "VSINSTALL="
set "VSVERSION="
if not exist "%VSWHERE%" goto find_vs_fallback
for /f "usebackq delims=" %%A in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSINSTALL=%%A"
for /f "usebackq delims=" %%A in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationVersion`) do set "VSVERSION=%%A"
goto find_vs_done

:find_vs_fallback
for %%R in (Enterprise Professional Community BuildTools) do (
    if not defined VSINSTALL if exist "C:\Program Files\Microsoft Visual Studio\18\%%R\Common7\Tools\VsDevCmd.bat" set "VSINSTALL=C:\Program Files\Microsoft Visual Studio\18\%%R"
    if not defined VSINSTALL if exist "C:\Program Files\Microsoft Visual Studio\2022\%%R\Common7\Tools\VsDevCmd.bat" set "VSINSTALL=C:\Program Files\Microsoft Visual Studio\2022\%%R"
    if not defined VSINSTALL if exist "C:\Program Files\Microsoft Visual Studio\2019\%%R\Common7\Tools\VsDevCmd.bat" set "VSINSTALL=C:\Program Files\Microsoft Visual Studio\2019\%%R"
)

:find_vs_done
if not defined VSINSTALL goto error_no_vs
set "VSGENERATOR="
set "VSMAJOR="
if defined VSVERSION for /f "tokens=1 delims=." %%V in ("%VSVERSION%") do set "VSMAJOR=%%V"
if not defined VSMAJOR (
    echo "%VSINSTALL%" | findstr /I /C:"\18\" >nul
    if not errorlevel 1 set "VSMAJOR=18"
    echo "%VSINSTALL%" | findstr /I /C:"\2022\" >nul
    if not errorlevel 1 set "VSMAJOR=17"
    echo "%VSINSTALL%" | findstr /I /C:"\2019\" >nul
    if not errorlevel 1 set "VSMAJOR=16"
)
if "%VSMAJOR%"=="18" set "VSGENERATOR=Visual Studio 18 2026"
if "%VSMAJOR%"=="17" set "VSGENERATOR=Visual Studio 17 2022"
if "%VSMAJOR%"=="16" set "VSGENERATOR=Visual Studio 16 2019"
if not defined VSGENERATOR goto error_unknown_vs

REM Select the MSVC 2019 (v142) build environment.
set "VCVARSALL=%VSINSTALL%\VC\Auxiliary\Build\vcvarsall.bat"
set "VSDEVCMD=%VSINSTALL%\Common7\Tools\VsDevCmd.bat"
if exist "%VCVARSALL%" goto call_vcvarsall
if not exist "%VSDEVCMD%" goto error_no_vcvarsall
echo [env]: calling "%VSDEVCMD%"
call "%VSDEVCMD%" -host_arch=amd64 -arch=amd64
if errorlevel 1 goto error_vcvarsall
goto env_ready

:call_vcvarsall
echo [env]: calling "%VCVARSALL%" x86_amd64 -vcvars_ver=14.29
call "%VCVARSALL%" x86_amd64 -vcvars_ver=14.29
if errorlevel 1 goto error_vcvarsall

:env_ready
REM Prefer the CMake bundled with Visual Studio: it can locate the newest
REM Visual Studio generators that a PATH CMake may not know about.
set "CMAKE_EXE="
if exist "%VSINSTALL%\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe" set "CMAKE_EXE=%VSINSTALL%\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
if not defined CMAKE_EXE for /f "delims=" %%C in ('where cmake 2^>nul') do if not defined CMAKE_EXE set "CMAKE_EXE=%%C"
if not defined CMAKE_EXE goto error_no_cmake

REM The Oracle SDK is external in both modes.  The legacy third-party and
REM MySQL/PostgreSQL roots are only defaulted when vcpkg is not selected.
if not defined FDOORACLE if exist "%SCRIPT_DIR%fdo_rdbms_thirdparty\oracle_x64\instantclient_12_2\sdk" set "FDOORACLE=%SCRIPT_DIR%fdo_rdbms_thirdparty\oracle_x64\instantclient_12_2\sdk"
if defined FDO_CMAKE_USES_VCPKG goto legacy_roots_done
if not defined FDOTHIRDPARTY if exist "%FDO_SRC%\Thirdparty" set "FDOTHIRDPARTY=%FDO_SRC%\Thirdparty"
if not defined FDOMYSQL if exist "%SCRIPT_DIR%fdo_rdbms_thirdparty\mysql_x64" set "FDOMYSQL=%SCRIPT_DIR%fdo_rdbms_thirdparty\mysql_x64"
if not defined FDOPOSTGRESQL if exist "%SCRIPT_DIR%fdo_rdbms_thirdparty\pgsql" set "FDOPOSTGRESQL=%SCRIPT_DIR%fdo_rdbms_thirdparty\pgsql"
:legacy_roots_done

REM The legacy build includes KingOracle whenever the Oracle SDK is found.
set "PROVIDER_ARGS="
if defined FDOORACLE if exist "%FDOORACLE%" set "PROVIDER_ARGS=-DFDO_WITH_KINGORACLE=ON"

if defined FDO_CMAKE_USES_VCPKG goto xerces_ready
if exist "%FDO_SRC%\Thirdparty\apache\xerces\src\xercesc\util\Xerces_autoconf_config.hpp" goto xerces_ready
echo [WARNING]: %FDO_SRC%\Thirdparty\apache\xerces\src\xercesc\util\Xerces_autoconf_config.hpp is missing.
echo Run the legacy third-party build once ^(fdo_rel.bat or fdo_dbg.bat without -ntp^) to regenerate the prebuilt third-party headers.
:xerces_ready

set "VCPKG_MODE_DESC=legacy Thirdparty (pass -vcpkg to opt in)"
if defined FDO_CMAKE_USES_VCPKG set "VCPKG_MODE_DESC=vcpkg manifest"

echo.
echo FDO_CMAKE_CONFIG = %FDO_CMAKE_CONFIG%
echo FDO_SRC          = %FDO_SRC%
echo BUILD_DIR        = %BUILD_DIR%
echo INSTALL_DIR      = %INSTALL_DIR%
echo VSINSTALL        = %VSINSTALL%
echo VSGENERATOR      = %VSGENERATOR%
echo CMAKE_EXE        = %CMAKE_EXE%
echo VCPKG_MODE       = %VCPKG_MODE_DESC%
if defined VCPKG_ROOT echo VCPKG_ROOT       = %VCPKG_ROOT%
if not defined FDO_CMAKE_USES_VCPKG echo FDOTHIRDPARTY    = %FDOTHIRDPARTY%
echo FDOORACLE        = %FDOORACLE%
if not defined FDO_CMAKE_USES_VCPKG echo FDOMYSQL         = %FDOMYSQL%
if not defined FDO_CMAKE_USES_VCPKG echo FDOPOSTGRESQL    = %FDOPOSTGRESQL%
if defined PROVIDER_ARGS echo PROVIDER_ARGS    = %PROVIDER_ARGS%
echo.

if not defined FDO_CLEAN goto skip_clean
if exist "%BUILD_DIR%" (
    echo [cmake]: removing build directory %BUILD_DIR%
    rmdir /s /q "%BUILD_DIR%"
    if exist "%BUILD_DIR%" goto error_clean
)
:skip_clean

if not exist "%BUILD_DIR%\CMakeCache.txt" goto check_mode_done
findstr /I /C:"CMAKE_TOOLCHAIN_FILE" "%BUILD_DIR%\CMakeCache.txt" | findstr /I /C:"vcpkg" >nul
if not errorlevel 1 goto cache_has_vcpkg
if defined FDO_CMAKE_USES_VCPKG goto error_vcpkg_mode_mismatch
goto check_mode_done
:cache_has_vcpkg
if not defined FDO_CMAKE_USES_VCPKG goto error_vcpkg_mode_mismatch
:check_mode_done

if exist "%BUILD_DIR%" goto build_dir_ready
mkdir "%BUILD_DIR%"
if errorlevel 1 goto error
:build_dir_ready

set "VCPKG_CONFIGURE_ARGS=-DFDO_USE_VCPKG=OFF -DCMAKE_TOOLCHAIN_FILE= -DFDO_USE_MARIADB=OFF"
if defined FDO_CMAKE_USES_VCPKG set "VCPKG_CONFIGURE_ARGS=-DFDO_USE_VCPKG=ON -DFDO_USE_MARIADB=ON"

echo [cmake]: configuring %FDO_CMAKE_CONFIG% (preset %PRESET_NAME%, generator %VSGENERATOR%)
"%CMAKE_EXE%" --preset %PRESET_NAME% -S "%FDO_SRC%" -G "%VSGENERATOR%" -B "%BUILD_DIR%" -DCMAKE_INSTALL_PREFIX="%INSTALL_DIR%" %PROVIDER_ARGS% %VCPKG_CONFIGURE_ARGS% %EXTRA_CONFIGURE_ARGS%
if errorlevel 1 goto error_configure
if defined FDO_ONLY_CONFIGURE goto done

echo [cmake]: building %FDO_CMAKE_CONFIG%
"%CMAKE_EXE%" --build "%BUILD_DIR%" --config %FDO_CMAKE_CONFIG% --parallel
if errorlevel 1 goto error_build

if defined FDO_SKIP_INSTALL goto done
echo [cmake]: installing %FDO_CMAKE_CONFIG% to %INSTALL_DIR%
"%CMAKE_EXE%" --install "%BUILD_DIR%" --config %FDO_CMAKE_CONFIG% --prefix "%INSTALL_DIR%"
if errorlevel 1 goto error_install
goto done

:show_help
echo.
echo fdo_cmake.bat - CMake build wrapper (MSVC 2019 / v142, x64)
echo.
echo Usage:
echo     fdo_cmake.bat [options]
echo     fdo_cmake_rel.bat [options]          (Release configuration)
echo     fdo_cmake_dbg.bat [options]          (Debug configuration)
echo.
echo With no options the Release configuration is configured with the
echo windows-release preset in fdo-rel, built and installed to
echo fdo-build\rel64\Fdo. Debug builds use the windows-debug preset in
echo fdo-dbg and install to fdo-build\dbg64\Fdo. The installed Bin, Lib
echo and Inc directories match the layout mapguide_rel_setup.bat and
echo mapguide_dbg_setup.bat consume.
echo.
echo Options:
echo     -c, -config, -configuration ^<name^>
echo                          Release or Debug (default Release).
echo     -b, -build ^<dir^>     CMake build directory
echo                          (default fdo-cmake-build\rel64 or dbg64).
echo     -o, -out ^<dir^>       Install/stage directory
echo                          (default fdo-build\rel64\Fdo or dbg64\Fdo).
echo     -clean               Remove the build directory before configuring.
echo     -only-configure      Stop after configure/generate.
echo     -no-install          Skip cmake --install.
echo     -vcpkg               Opt in to the vcpkg manifest third-party libraries
echo                          (default uses the legacy Thirdparty tree).
echo     -h, -help, -?        Show this help and exit.
echo.
echo Any other argument is forwarded to the cmake configure step unchanged.
echo Quote arguments containing '=', for example:
echo     fdo_cmake.bat "-DFDO_WITH_ALL_PROVIDERS=ON"
echo     fdo_cmake.bat "-DFDO_ALLOW_NON_V142=ON"
echo     fdo_cmake.bat "-DFDO_BUILD_MANAGED=OFF"
echo.
echo Prerequisites: without -vcpkg, the prebuilt Windows third-party libraries
echo under fdo-rel\Thirdparty (or FDOTHIRDPARTY), and optionally the MySQL,
echo PostgreSQL and Oracle clients under fdo_rdbms_thirdparty (or
echo FDOMYSQL, FDOPOSTGRESQL and FDOORACLE; KingOracle is enabled when
echo FDOORACLE is found).  With -vcpkg, third-party libraries come from the
echo source tree's vcpkg manifest; the vcpkg bundled with Visual Studio is
echo found automatically or set VCPKG_ROOT to another vcpkg installation,
echo and only the external Oracle client is taken from fdo_rdbms_thirdparty.
echo Use -clean when switching an existing build directory between legacy
echo and -vcpkg configurations.
echo The wrapper selects the Visual Studio generator it finds, calls
echo vcvarsall with the v142 toolset and prefers the CMake bundled with
echo Visual Studio.
echo.
echo Examples:
echo     fdo_cmake_rel.bat -clean
echo     fdo_cmake_dbg.bat -only-configure
echo     fdo_cmake_rel.bat -vcpkg -clean
echo     fdo_cmake_rel.bat "-DFDO_BUILD_MANAGED=OFF"
echo.
exit /B 0

:error_bad_config
echo [ERROR]: -configuration requires Release or Debug
exit /B 1

:error_missing_build_dir
echo [ERROR]: -build requires a directory
exit /B 1

:error_missing_install_dir
echo [ERROR]: -out requires a directory
exit /B 1

:error_no_fdo_src
echo [ERROR]: FDO CMake project not found at %FDO_SRC%
exit /B 1

:error_no_thirdparty
echo [ERROR]: Prebuilt FDO third-party tree not found at %FDO_SRC%\Thirdparty
exit /B 1

:error_no_vcpkg_support
echo [ERROR]: %FDO_SRC% does not contain the vcpkg manifest or cmake\toolchains\vcpkg.cmake
exit /B 1

:error_vcpkg_mode_mismatch
echo [ERROR]: %BUILD_DIR% was configured with a different third-party mode.
echo Run with -clean, or pass the same -vcpkg setting used to create the build.
exit /B 1

:error_no_vs
echo [ERROR]: Could not locate a Visual Studio installation with the C++ x64 toolset
exit /B 1

:error_unknown_vs
echo [ERROR]: Unsupported Visual Studio version at %VSINSTALL% ^(major %VSMAJOR%^)
echo Supported generators: Visual Studio 16 2019, 17 2022 and 18 2026.
exit /B 1

:error_no_vcvarsall
echo [ERROR]: Could not find vcvarsall.bat or VsDevCmd.bat under %VSINSTALL%
exit /B 1

:error_vcvarsall
echo [ERROR]: Failed to initialize the Visual Studio build environment
exit /B 1

:error_no_cmake
echo [ERROR]: Could not find cmake.exe in Visual Studio or on PATH
exit /B 1

:error_clean
echo [ERROR]: Could not remove build directory %BUILD_DIR%
exit /B 1

:error_configure
echo [ERROR]: CMake configure failed
exit /B 1

:error_build
echo [ERROR]: CMake build failed
exit /B 1

:error_install
echo [ERROR]: CMake install failed
exit /B 1

:error
echo [ERROR]: There was an error building the component
exit /B 1

:done
echo [cmake]: done
exit /B 0
