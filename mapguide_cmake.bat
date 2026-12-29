@echo off
setlocal EnableExtensions

REM Directory where this script resides (trailing backslash included)
set "SCRIPT_DIR=%~dp0"
set "MG_SRC=%SCRIPT_DIR%MgDev"
set "MG_CMAKE_CONFIG=Release"
set "BUILD_DIR="
set "INSTALL_DIR="
set "MG_CLEAN="
set "MG_ONLY_CONFIGURE="
set "MG_SKIP_FUSION="
set "MG_SKIP_TESTPACK="
set "MG_SKIP_INSTALL="
set "MG_SKIP_OEM="
set "MG_CMAKE_USES_VCPKG="
set "EXTRA_CONFIGURE_ARGS="

REM ===========================================================================
REM  CMake build wrapper for MapGuide on Windows (MSVC 2019 / v142).
REM
REM  With no arguments this configures, builds, stages and installs the
REM  Release configuration through the MgDev CMake build into
REM  mg-cmake-build\rel64 and mg-install\rel64.
REM
REM  Run "mapguide_cmake.bat -h" for the available options. The legacy
REM  MSBuild wrappers (mapguide_rel.bat / mapguide_dbg.bat) are unchanged
REM  and remain available as the reference build.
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
if /I "%~1"=="-no-fusion"        goto set_skip_fusion
if /I "%~1"=="-no-testpack"      goto set_skip_testpack
if /I "%~1"=="-no-install"       goto set_skip_install
if /I "%~1"=="-no-oem"           goto set_skip_oem
if /I "%~1"=="-vcpkg"            goto set_vcpkg
REM Anything else is forwarded to the cmake configure step unchanged. Quote
REM arguments that contain '=' so cmd.exe does not split them, for example
REM "mapguide_cmake.bat -DMG_ALLOW_NON_V142=ON".
set "EXTRA_CONFIGURE_ARGS=%EXTRA_CONFIGURE_ARGS% %1"
shift
goto parse_args

REM cmd.exe splits an argument on '=', so "-c=Debug" arrives here as the two
REM parameters "-c" and "Debug", and both spellings end up on this path.
:get_config
if "%~2"=="" goto error_bad_config
set "MG_CMAKE_CONFIG=%~2"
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
set "MG_CLEAN=1"
shift
goto parse_args

:set_only_configure
set "MG_ONLY_CONFIGURE=1"
shift
goto parse_args

:set_skip_fusion
set "MG_SKIP_FUSION=1"
shift
goto parse_args

:set_skip_testpack
set "MG_SKIP_TESTPACK=1"
shift
goto parse_args

:set_skip_install
set "MG_SKIP_INSTALL=1"
shift
goto parse_args

:set_skip_oem
set "MG_SKIP_OEM=1"
shift
goto parse_args

:set_vcpkg
set "MG_CMAKE_USES_VCPKG=1"
shift
goto parse_args

:args_parsed
if /I "%MG_CMAKE_CONFIG%"=="Debug" goto config_debug
if /I "%MG_CMAKE_CONFIG%"=="Release" goto config_release
goto error_bad_config

:config_debug
set "MG_CMAKE_CONFIG=Debug"
if not defined BUILD_DIR set "BUILD_DIR=%SCRIPT_DIR%mg-cmake-build\dbg64"
if not defined INSTALL_DIR set "INSTALL_DIR=%SCRIPT_DIR%mg-install\dbg64"
set "PRESET_NAME=windows-v142-debug"
goto config_ready

:config_release
set "MG_CMAKE_CONFIG=Release"
if not defined BUILD_DIR set "BUILD_DIR=%SCRIPT_DIR%mg-cmake-build\rel64"
if not defined INSTALL_DIR set "INSTALL_DIR=%SCRIPT_DIR%mg-install\rel64"
set "PRESET_NAME=windows-v142-release"
goto config_ready

:config_ready
if not exist "%MG_SRC%\CMakeLists.txt" goto error_no_mgdev
if not exist "%MG_SRC%\CMakePresets.json" goto error_no_mgdev
if not exist "%MG_SRC%\Oem\FDO\Inc" goto error_no_fdo
if defined MG_CMAKE_USES_VCPKG (
    if not exist "%MG_SRC%\vcpkg.json" goto error_no_vcpkg_support
    if not exist "%MG_SRC%\cmake\toolchains\vcpkg.cmake" goto error_no_vcpkg_support
)

REM The version stamp written by mapguide_*_setup.bat feeds MG_VERSION_REV.
set "MG_VER_MAJOR=4"
set "MG_VER_MINOR=0"
set "MG_VER_REV="
set "VERSION_ARGS="
set "MG_VER_REV_FILE=%SCRIPT_DIR%mapguide_%MG_VER_MAJOR%%MG_VER_MINOR%_revision.txt"
if exist "%MG_VER_REV_FILE%" set /p MG_VER_REV=<"%MG_VER_REV_FILE%"
if defined MG_VER_REV set "VERSION_ARGS=-DMG_VERSION_REV=%MG_VER_REV%"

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

REM Tool roots for the bindings/staging steps, matching setenvironment64.bat.
if not defined SWIG_DIR if exist "C:\swigwin-4.3.1\swig.exe" set "SWIG_DIR=C:\swigwin-4.3.1"
if defined SWIG_DIR if not defined SWIG_EXECUTABLE set "SWIG_EXECUTABLE=%SWIG_DIR%\swig.exe"
if not defined ANT_HOME if exist "C:\apache-ant\bin\ant.bat" set "ANT_HOME=C:\apache-ant"
if not defined JAVA_HOME if exist "C:\Program Files\Java\jdk1.8.0_261\bin\java.exe" set "JAVA_HOME=C:\Program Files\Java\jdk1.8.0_261"
if not defined DOTNET for /f "delims=" %%D in ('where dotnet 2^>nul') do if not defined DOTNET set "DOTNET=%%D"
if defined ANT_HOME set "PATH=%PATH%;%ANT_HOME%\bin"

echo.
echo MG_CMAKE_CONFIG = %MG_CMAKE_CONFIG%
echo MG_SRC          = %MG_SRC%
echo BUILD_DIR       = %BUILD_DIR%
echo INSTALL_DIR     = %INSTALL_DIR%
echo VSINSTALL       = %VSINSTALL%
echo VSGENERATOR     = %VSGENERATOR%
echo CMAKE_EXE       = %CMAKE_EXE%
set "VCPKG_MODE_DESC=legacy OEM (pass -vcpkg to opt in)"
if defined MG_CMAKE_USES_VCPKG set "VCPKG_MODE_DESC=vcpkg manifest"
echo VCPKG_MODE      = %VCPKG_MODE_DESC%
if defined VCPKG_ROOT echo VCPKG_ROOT      = %VCPKG_ROOT%
echo SWIG_DIR        = %SWIG_DIR%
echo JAVA_HOME       = %JAVA_HOME%
echo ANT_HOME        = %ANT_HOME%
echo DOTNET          = %DOTNET%
if defined MG_VER_REV echo MG_VER_REV      = %MG_VER_REV%
echo.

if not defined MG_CLEAN goto skip_clean
if exist "%BUILD_DIR%" (
    echo [cmake]: removing build directory %BUILD_DIR%
    rmdir /s /q "%BUILD_DIR%"
    if exist "%BUILD_DIR%" goto error_clean
)
:skip_clean

if not exist "%BUILD_DIR%\CMakeCache.txt" goto check_mode_done
findstr /I /C:"CMAKE_TOOLCHAIN_FILE" "%BUILD_DIR%\CMakeCache.txt" | findstr /I /C:"vcpkg" >nul
if not errorlevel 1 goto cache_has_vcpkg
if defined MG_CMAKE_USES_VCPKG goto error_vcpkg_mode_mismatch
goto check_mode_done
:cache_has_vcpkg
if not defined MG_CMAKE_USES_VCPKG goto error_vcpkg_mode_mismatch
:check_mode_done

if exist "%BUILD_DIR%" goto build_dir_ready
mkdir "%BUILD_DIR%"
if errorlevel 1 goto error
:build_dir_ready

if defined MG_SKIP_OEM set "EXTRA_CONFIGURE_ARGS=%EXTRA_CONFIGURE_ARGS% -DMG_WIN_BUILD_OEM=OFF"

set "VCPKG_CONFIGURE_ARGS=-DMG_USE_VCPKG=OFF -DCMAKE_TOOLCHAIN_FILE="
if defined MG_CMAKE_USES_VCPKG set "VCPKG_CONFIGURE_ARGS=-DMG_USE_VCPKG=ON"

echo [cmake]: configuring %MG_CMAKE_CONFIG% (preset %PRESET_NAME%, generator %VSGENERATOR%)
"%CMAKE_EXE%" --preset %PRESET_NAME% -S "%MG_SRC%" -G "%VSGENERATOR%" -B "%BUILD_DIR%" -DCMAKE_INSTALL_PREFIX="%INSTALL_DIR%" %VCPKG_CONFIGURE_ARGS% %VERSION_ARGS% %EXTRA_CONFIGURE_ARGS%
if errorlevel 1 goto error_configure
if defined MG_ONLY_CONFIGURE goto done

echo [cmake]: building %MG_CMAKE_CONFIG%
"%CMAKE_EXE%" --build "%BUILD_DIR%" --config %MG_CMAKE_CONFIG% --parallel
if errorlevel 1 goto error_build

if defined MG_SKIP_FUSION goto skip_fusion
echo [cmake]: staging Fusion web application
"%CMAKE_EXE%" --build "%BUILD_DIR%" --config %MG_CMAKE_CONFIG% --target WindowsStageFusion
if errorlevel 1 goto error_stage
:skip_fusion

if defined MG_SKIP_TESTPACK goto skip_testpack
if /I not "%MG_CMAKE_CONFIG%"=="Release" goto skip_testpack
echo [cmake]: generating Release test pack
"%CMAKE_EXE%" --build "%BUILD_DIR%" --config Release --target WindowsTestPack
if errorlevel 1 goto error_stage
:skip_testpack

if defined MG_SKIP_INSTALL goto done
echo [cmake]: installing %MG_CMAKE_CONFIG% to %INSTALL_DIR%
"%CMAKE_EXE%" --install "%BUILD_DIR%" --config %MG_CMAKE_CONFIG% --prefix "%INSTALL_DIR%"
if errorlevel 1 goto error_install
goto done

:show_help
echo.
echo mapguide_cmake.bat - CMake build wrapper (MSVC 2019 / v142, x64)
echo.
echo Usage:
echo     mapguide_cmake.bat [options]
echo     mapguide_cmake_rel.bat [options]     (Release configuration)
echo     mapguide_cmake_dbg.bat [options]     (Debug configuration)
echo.
echo With no options the Release configuration is configured with the
echo windows-v142-release preset, built (including the vendored OEM
echo libraries from Oem\Oem.sln when MG_WIN_BUILD_OEM=ON, the default),
echo staged (Fusion and Release test pack) and installed to
echo mg-install\rel64. Debug builds use the windows-v142-debug preset and
echo mg-install\dbg64; the Release-only test pack step is skipped for Debug.
echo.
echo Options:
echo     -c, -config, -configuration ^<name^>
echo                          Release or Debug (default Release).
echo     -b, -build ^<dir^>     CMake build directory
echo                          (default mg-cmake-build\rel64 or dbg64).
echo     -o, -out ^<dir^>       Install/stage directory
echo                          (default mg-install\rel64 or dbg64).
echo     -clean               Remove the build directory before configuring.
echo     -only-configure      Stop after configure/generate.
echo     -no-fusion           Skip the WindowsStageFusion step.
echo     -no-testpack         Skip the WindowsTestPack step.
echo     -no-install          Skip cmake --install.
echo     -no-oem              Skip building the OEM libraries with MSBuild
echo                          (MG_WIN_BUILD_OEM=OFF); requires an already
echo                          built Oem tree.
echo     -vcpkg               Opt in to the vcpkg manifest third-party
echo                          libraries (default configures the preset without
echo                          the vcpkg toolchain and uses the legacy OEM path).
echo     -h, -help, -?        Show this help and exit.
echo.
echo Any other argument is forwarded to the cmake configure step unchanged.
echo Quote arguments containing '=', for example:
echo     mapguide_cmake.bat "-DMG_ALLOW_NON_V142=ON"
echo.
echo Prerequisites: stage the FDO SDK first with mapguide_rel_setup.bat or
echo mapguide_dbg_setup.bat. Oem\php and Oem\httpd are prebuilt and tracked
echo in the source tree. Without -vcpkg the OEM libraries (ACE, dbxml/
echo Xerces/XQilla/DWF/GD/GEOS/JsonCpp) are built from Oem\Oem.sln with
echo MSBuild as part of the CMake build. With -vcpkg the third-party
echo libraries come from the vcpkg manifest (ACE, GEOS, xerces-c and libgd
echo dynamic, the rest static through the overlay triplet) and the Oem build
echo is reduced to DBXML/XQilla, its private legacy Xerces and the DWF
echo Toolkit; the vcpkg bundled with Visual Studio is found automatically or
echo set VCPKG_ROOT to another vcpkg installation. Use -clean when switching
echo an existing build directory between legacy and -vcpkg configurations.
echo The wrapper selects the Visual Studio generator it finds, calls
echo vcvarsall with the v142 toolset and prefers the CMake bundled with
echo Visual Studio. SWIG_DIR, JAVA_HOME, ANT_HOME and DOTNET are taken from
echo the environment, with the usual local defaults when they are not set.
echo.
echo Examples:
echo     mapguide_cmake_rel.bat -clean
echo     mapguide_cmake_dbg.bat -only-configure
echo     mapguide_cmake_rel.bat -vcpkg -clean
echo     mapguide_cmake.bat -configuration Debug -o=D:\stage\dbg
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

:error_no_mgdev
echo [ERROR]: MgDev CMake project not found at %MG_SRC%
exit /B 1

:error_no_fdo
echo [ERROR]: FDO SDK not staged at %MG_SRC%\Oem\FDO
echo Run mapguide_rel_setup.bat or mapguide_dbg_setup.bat first.
exit /B 1

:error_no_vcpkg_support
echo [ERROR]: %MG_SRC% does not contain the vcpkg manifest or cmake\toolchains\vcpkg.cmake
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

:error_stage
echo [ERROR]: Windows staging step failed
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
