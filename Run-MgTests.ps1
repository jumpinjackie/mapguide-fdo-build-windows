<#
.SYNOPSIS
    Unified MapGuide server unit-test runner.

.DESCRIPTION
    Runs the MapGuide server test module (MgUnitTesting.dll) through the
    product's own entry point, "mgserver test <scope>[,<scope>...]", against
    the Debug or Release build tree. The server starts and stops itself around
    the run, so nothing has to be installed, configured or left running.

    By default every requested scope is passed to a single mgserver process,
    so a multi-scope run costs one server start and stop, not one per scope.
    Use -PerScope to run each scope in its own process (and get a log and a
    summary row per scope).

    Console output is streamed live and a copy is tee'd to a log file under
    the top-level 'testlogs' directory, next to the FDO suite logs.

    The test data the suites read lives in MgDev\UnitTest\TestData and is
    staged to <server bin>\..\UnitTestFiles by the server build's PostBuild
    step (or, for the CMake build, into the build tree's
    Server\src\Core\UnitTestFiles directory), which is the path the test
    module reads. A missing executable or a missing test-data directory is
    reported as SKIPPED, not as a pass.

.PARAMETER Configuration
    Which build tree to target: 'Release' (default) or 'Debug'. With the
    default -BuildSystem Legacy the tests run against the build output in
    MgDev\Server\bin\<Configuration>64, so the tree has to have been built
    with mapguide_rel.bat / mapguide_dbg.bat. With -BuildSystem CMake they
    run against the CMake build tree (see -BuildSystem).

    Release is the default because that is the configuration that is normally
    built here and the one the rendering-heavy suites were timed on; a Debug
    pass does not validate the Release build, and vice versa, so run both when
    a change could behave differently under optimization.

.PARAMETER BuildSystem
    Which build tree layout to target: 'Legacy' (default) or 'CMake'.

    'Legacy' reads the MSBuild output in MgDev\Server\bin\<Configuration>64
    produced by mapguide_rel.bat / mapguide_dbg.bat.

    'CMake' reads the out-of-source CMake build tree produced by
    mapguide_cmake_rel.bat / mapguide_cmake_dbg.bat (mg-cmake-build\rel64 or
    dbg64) or by the windows-v142-release/debug presets
    (mgdev-build-windows-v142-release/debug, or the -vs2026 variants). It runs mgserver.exe from
    Server\src\Core\<Configuration> and reads the test data from
    Server\src\Core\UnitTestFiles. It also prepares the build-tree runtime
    prerequisites: an FDO directory beside mgserver.exe, the CS-Map
    dictionaries path resolved by serverconfig.ini, and the product/OEM DLL
    directories on PATH.

.PARAMETER CMakeBuildDir
    The CMake build directory to use with -BuildSystem CMake. When omitted
    the runner uses mg-cmake-build\<rel64|dbg64> if it contains a
    CMakeCache.txt, otherwise the preset build directory
    mgdev-build-windows-v142-<release|debug> (or its -vs2026 variant).

.PARAMETER Test
    One or more scopes to run. Names are case-insensitive.
    'All' (default) runs every scope.

    A scope is a Catch2 tag registered by the test module, and it corresponds
    to one test source file under MgDev\Server\src\UnitTesting. -List prints
    the mapping, including which product code each one covers.

.PARAMETER PerScope
    Run each scope in its own mgserver process, as previous versions of this
    script did. The default is one process for the whole selection, which is
    cheaper; use this when a per-scope log or a per-scope pass/fail verdict is
    wanted, for example while bisecting a failure.

.PARAMETER List
    Print the available scopes (and the command each would run for the
    selected -Configuration) and exit without running anything.

.EXAMPLE
    .\Run-MgTests.ps1

.EXAMPLE
    .\Run-MgTests.ps1 -Test Misc

.EXAMPLE
    .\Run-MgTests.ps1 -Configuration Debug -Test FeatureService

.EXAMPLE
    .\Run-MgTests.ps1 -Test Geometry, MdfModel

.EXAMPLE
    .\Run-MgTests.ps1 -PerScope -Test Geometry, MdfModel

.EXAMPLE
    .\Run-MgTests.ps1 -List

.EXAMPLE
    .\Run-MgTests.ps1 -BuildSystem CMake -Test Misc

.NOTES
    Each scope must be the bare suite name. The test module splits the
    selection on commas, semicolons and whitespace, brackets each name
    ("[...]") and hands the set to Catch2, and the per-suite test-data setup
    matches the same bare name, so passing a tag expression such as
    "Misc]~[SlowTests" (which does parse as a Catch2 filter) is split into
    names that match nothing, runs the tests with none of their data prepared
    and fails them for the wrong reason.
#>
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')]
    [string] $Configuration = 'Release',

    [ValidateSet('Legacy', 'CMake')]
    [string] $BuildSystem = 'Legacy',

    [string] $CMakeBuildDir = '',

    [string[]] $Test = @('All'),

    [switch] $PerScope,

    [switch] $List
)

# The Debug/Release build trees live next to this script.
$BuildRoot = $PSScriptRoot
# All tee'd log files are collected here.
$LogRoot = Join-Path $BuildRoot 'testlogs'

# --- Test definitions ------------------------------------------------------
# Key is the scope accepted by "mgserver test", which is the Catch2 tag the
# suite registers. Source is the file that registers it and Covers names the
# product area the suite exercises, so a change can be matched to a scope.
$TestTable = [ordered]@{
    'CoordinateSystem'   = @{ Source = 'TestCoordinateSystem.cpp';   Covers = 'Common\CoordinateSystem' }
    'DrawingService'     = @{ Source = 'TestDrawingService.cpp';     Covers = 'Server\Services\Drawing' }
    'FeatureService'     = @{ Source = 'TestFeatureService.cpp';     Covers = 'Server\Services\Feature' }
    'Geometry'           = @{ Source = 'TestGeometry.cpp';           Covers = 'Common\Geometry' }
    'GwsQueryEngine'     = @{ Source = 'TestGwsQueryEngine.cpp';     Covers = 'Server\Gws\GwsQueryEngine (join algorithms)' }
    'KmlService'         = @{ Source = 'TestKmlService.cpp';         Covers = 'Server\Services\Kml' }
    'LogManager'         = @{ Source = 'TestLogManager.cpp';         Covers = 'Server\Common\LogManager' }
    'MappingService'     = @{ Source = 'TestMappingService.cpp';     Covers = 'Server\Services\Mapping' }
    'MdfModel'           = @{ Source = 'TestMdfModel.cpp';           Covers = 'Common\MdfModel, Common\MdfParser' }
    'Misc'               = @{ Source = 'TestMisc.cpp';               Covers = 'Common (misc), Server\Services\Resource, Server\Services\Site' }
    'Performance'        = @{ Source = 'TestPerformance.cpp';        Covers = 'Server performance checks' }
    'RenderingService'   = @{ Source = 'TestRenderingService.cpp';   Covers = 'Server\Services\Rendering' }
    'RasterStylization'  = @{ Source = 'TestRasterStylization.cpp';  Covers = 'Server\Renderers (raster)' }
    'ResourceService'    = @{ Source = 'TestResourceService.cpp';    Covers = 'Server\Services\Resource' }
    'ServerAdminService' = @{ Source = 'TestServerAdminService.cpp'; Covers = 'Server\Services\ServerAdmin' }
    'ServerManager'      = @{ Source = 'TestServerManager.cpp';      Covers = 'Server\Core\ServerManager' }
    'ServiceManager'     = @{ Source = 'TestServiceManager.cpp';     Covers = 'Server\Core\ServiceManager' }
    'SiteManager'        = @{ Source = 'TestSiteManager.cpp';        Covers = 'Server\Core\SiteManager' }
    'SiteService'        = @{ Source = 'TestSiteService.cpp';        Covers = 'Server\Services\Site' }
    'Stylization'        = @{ Source = 'TestStylization.cpp';        Covers = 'Server\Renderers (vector stylization helpers)' }
    'TileService'        = @{ Source = 'TestTileService.cpp';        Covers = 'Server\Services\Tile' }
    'ProfilingService'   = @{ Source = 'TestProfilingService.cpp';   Covers = 'Server\Services\Profiling' }
    'TransformMesh'      = @{ Source = 'TestTransformMesh.cpp';      Covers = 'Common\Geometry (transform mesh)' }
}

# --- Build tree selection --------------------------------------------------
$ConfigMap = @{
    Debug   = @{ Bin = 'MgDev\Server\bin\Debug64';   Prefix = 'MgDbg64'; CMakeDir = 'dbg64'; PresetDir = 'mgdev-build-windows-v142-debug';  FdoBin = 'Debug64' }
    Release = @{ Bin = 'MgDev\Server\bin\Release64'; Prefix = 'MgRel64'; CMakeDir = 'rel64'; PresetDir = 'mgdev-build-windows-v142-release'; FdoBin = 'Release64' }
}

function Resolve-CMakeBuildDir {
    if (-not [string]::IsNullOrWhiteSpace($CMakeBuildDir)) {
        return $CMakeBuildDir
    }
    $cfg = $ConfigMap[$Configuration]
    $wrapperDir = Join-Path $BuildRoot "mg-cmake-build\$($cfg.CMakeDir)"
    if (Test-Path -LiteralPath (Join-Path $wrapperDir 'CMakeCache.txt') -PathType Leaf) {
        return $wrapperDir
    }
    foreach ($presetDirName in @($cfg.PresetDir, "$($cfg.PresetDir)-vs2026")) {
        $presetDir = Join-Path $BuildRoot $presetDirName
        if (Test-Path -LiteralPath (Join-Path $presetDir 'CMakeCache.txt') -PathType Leaf) {
            return $presetDir
        }
    }
    return $wrapperDir
}

$CMakeRoot = if ($BuildSystem -eq 'CMake') { Resolve-CMakeBuildDir } else { $null }

function Get-TestBuildPaths {
    $cfg = $ConfigMap[$Configuration]
    if ($BuildSystem -eq 'CMake') {
        $wd = Join-Path $CMakeRoot "Server\src\Core\$Configuration"
        return @{
            WorkDir  = $wd
            Exe      = Join-Path $wd 'mgserver.exe'
            TestData = Join-Path $CMakeRoot 'Server\src\Core\UnitTestFiles'
            Prefix   = $cfg.Prefix
            Display  = "$wd (CMake build $CMakeRoot)"
        }
    }
    $wd = Join-Path $BuildRoot $cfg.Bin
    return @{
        WorkDir  = $wd
        Exe      = Join-Path $wd 'mgserver.exe'
        TestData = Join-Path (Split-Path -Parent $wd) 'UnitTestFiles'
        Prefix   = $cfg.Prefix
        Display  = $wd
    }
}

function Get-CommandParts {
    param([string] $Name)

    $paths = Get-TestBuildPaths
    return [pscustomobject]@{
        Name      = $Name
        Label     = $Name
        WorkDir   = $paths.WorkDir
        Exe       = $paths.Exe
        TestData  = $paths.TestData
        Log       = Join-Path $LogRoot ('{0}_{1}.txt' -f $paths.Prefix, $Name)
        Args      = @('test', $Name)
    }
}

# One parts object for a selection of scopes, which one mgserver process
# receives as a comma-delimited list.
function Get-RunParts {
    param([string[]] $Names)

    if ($Names.Count -eq 1) {
        $label = $Names[0]
        $logName = $Names[0]
    }
    elseif ($Names.Count -eq $TestTable.Count) {
        $label = "All ($($Names.Count) scopes)"
        $logName = 'All'
    }
    else {
        $label = $Names -join ', '
        $logName = '{0}_and_{1}_more' -f $Names[0], ($Names.Count - 1)
    }

    $paths = Get-TestBuildPaths
    return [pscustomobject]@{
        Name      = $Names -join ','
        Label     = $label
        WorkDir   = $paths.WorkDir
        Exe       = $paths.Exe
        TestData  = $paths.TestData
        Log       = Join-Path $LogRoot ('{0}_{1}.txt' -f $paths.Prefix, $logName)
        Args      = @('test', ($Names -join ','))
    }
}

function Format-Elapsed {
    param([TimeSpan] $Elapsed)
    if ($Elapsed.TotalHours -ge 1) {
        return ('{0}h {1}m {2:0.0}s' -f [int] $Elapsed.TotalHours, $Elapsed.Minutes, ($Elapsed.Seconds + $Elapsed.Milliseconds / 1000))
    }
    if ($Elapsed.TotalMinutes -ge 1) {
        return ('{0}m {1:0.0}s' -f [int] $Elapsed.TotalMinutes, ($Elapsed.Seconds + $Elapsed.Milliseconds / 1000))
    }
    return ('{0:0.00}s' -f $Elapsed.TotalSeconds)
}

function Resolve-TestNames {
    param([string[]] $Requested)
    $resolved = New-Object System.Collections.Generic.List[string]
    foreach ($name in $Requested) {
        if ($name -ieq 'All') {
            foreach ($key in $TestTable.Keys) { $resolved.Add([string] $key) }
            continue
        }
        $match = $TestTable.Keys | Where-Object { $_ -ieq $name }
        if ($match) {
            $resolved.Add([string] $match)
        }
        else {
            Write-Warning "Unknown test scope '$name' (use -List to see available scopes)."
        }
    }

    # De-duplicate while preserving order.
    $seen = @{}
    return @($resolved | Where-Object { -not $seen[$_] -and ($seen[$_] = $true) })
}

# The test cases live in MgUnitTesting.dll, so a rebuild of that module is what
# makes an edited or added test case visible. A binary older than the newest
# test source silently runs the previous tests and reports a green result, which
# is the one failure mode this runner cannot see for itself.
function Test-TestModuleAge {
    param([pscustomobject] $Parts)

    $module = if ($Configuration -eq 'Debug') { 'MgUnitTestingd.dll' } else { 'MgUnitTesting.dll' }
    $modulePath = Join-Path (Split-Path -Parent $Parts.Exe) $module
    $sourceDir = Join-Path $BuildRoot 'MgDev\Server\src\UnitTesting'
    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) { return }
    if (-not (Test-Path -LiteralPath $sourceDir -PathType Container)) { return }

    $newest = Get-ChildItem -LiteralPath $sourceDir -Filter '*.cpp' -File |
        Sort-Object -Property LastWriteTime -Descending | Select-Object -First 1
    if ($null -eq $newest) { return }

    if ((Get-Item -LiteralPath $modulePath).LastWriteTime -lt $newest.LastWriteTime) {
        $wrapper = if ($BuildSystem -eq 'CMake') {
            if ($Configuration -eq 'Debug') { 'mapguide_cmake_dbg.bat' } else { 'mapguide_cmake_rel.bat' }
        }
        else {
            if ($Configuration -eq 'Debug') { 'mapguide_dbg.bat -w=server' } else { 'mapguide_rel.bat -w=server' }
        }
        Write-Warning ("{0} is older than {1}; rebuild with '{2}', or the tests that ran are the previous ones." -f $module, $newest.Name, $wrapper)
    }
}

function Get-CMakeCacheVariable {
    param([string] $Name)
    $cachePath = Join-Path $CMakeRoot 'CMakeCache.txt'
    if (-not (Test-Path -LiteralPath $cachePath -PathType Leaf)) { return $null }
    $pattern = '^{0}:[^=]*=(.*)$' -f [regex]::Escape($Name)
    foreach ($line in Get-Content -LiteralPath $cachePath) {
        if ($line -match $pattern) { return $Matches[1].Trim() }
    }
    return $null
}

# Prepares the build-tree runtime prerequisites of a CMake build: the FDO
# runtime beside mgserver.exe (serverconfig.ini uses a relative FdoPath), the
# CS-Map dictionaries path serverconfig.ini resolves relative to the server
# binary, and the product/OEM DLL directories on PATH. Everything is created
# inside the build tree, never in the source tree.
function Initialize-CMakeTestEnvironment {
    $cfg = $ConfigMap[$Configuration]
    $paths = Get-TestBuildPaths
    $wd = $paths.WorkDir

    $fdoBin = Join-Path $BuildRoot "MgDev\Oem\FDO\Bin\$($cfg.FdoBin)"
    $fdoLink = Join-Path $wd 'FDO'
    if (-not (Test-Path -LiteralPath $fdoLink) -and (Test-Path -LiteralPath $fdoBin -PathType Container)) {
        try {
            New-Item -ItemType Junction -Path $fdoLink -Target $fdoBin -Force | Out-Null
        }
        catch {
            Write-Warning "Could not link the FDO runtime into ${fdoLink}: $($_.Exception.Message)"
        }
    }

    $dictLink = Join-Path $CMakeRoot 'Server\Oem\CsMap\CsMapDev\Dictionaries'
    $cmakeDict = Join-Path $CMakeRoot 'Oem\CsMapLibrary\CsMap_Install\Dictionaries'
    if (-not (Test-Path -LiteralPath $dictLink) -and (Test-Path -LiteralPath $cmakeDict -PathType Container)) {
        New-Item -ItemType Directory -Path (Split-Path -Parent $dictLink) -Force | Out-Null
        try {
            New-Item -ItemType Junction -Path $dictLink -Target $cmakeDict -Force | Out-Null
        }
        catch {
            Write-Warning "Could not link the CS-Map dictionaries into ${dictLink}: $($_.Exception.Message)"
        }
    }

    $dllDirs = New-Object System.Collections.Generic.List[string]
    foreach ($pattern in @('Common\*', 'Server\src\Common\*', 'Server\src\Gws\*', 'Server\src\Services\*')) {
        foreach ($dir in @(Get-ChildItem -Path (Join-Path $CMakeRoot $pattern) -Directory -ErrorAction SilentlyContinue)) {
            $dllDirs.Add((Join-Path $dir.FullName $Configuration))
        }
    }
    $dllDirs.Add($wd)
    $dllDirs.Add((Join-Path $CMakeRoot "Server\src\UnitTesting\$Configuration"))

    $oem = Join-Path $BuildRoot 'MgDev\Oem'
    $useVcpkg = ((Get-CMakeCacheVariable 'MG_USE_VCPKG') -ieq 'ON')
    if ($useVcpkg) {
        $vcpkgInstalled = Get-CMakeCacheVariable 'VCPKG_INSTALLED_DIR'
        $vcpkgTriplet = Get-CMakeCacheVariable 'VCPKG_TARGET_TRIPLET'
        if (-not [string]::IsNullOrWhiteSpace($vcpkgInstalled) -and -not [string]::IsNullOrWhiteSpace($vcpkgTriplet)) {
            $vcpkgRoot = Join-Path $vcpkgInstalled $vcpkgTriplet
            $vcpkgBin = if ($Configuration -eq 'Debug') { Join-Path $vcpkgRoot 'debug\bin' } else { Join-Path $vcpkgRoot 'bin' }
            $dllDirs.Add($vcpkgBin)
        }
        $dbxmlConfig = if ($Configuration -eq 'Debug') { 'Debug' } else { 'Release' }
        $dllDirs.Add((Join-Path $oem "dbxml\bin64\$dbxmlConfig"))
    }
    else {
        $oemConfig = if ($Configuration -eq 'Debug') {
            @{ Ace = 'Debug'; Dbxml = 'Debug'; Geos = 'Debug64'; Gd = 'Debug64'; Json = 'Debug' }
        }
        else {
            @{ Ace = 'Release'; Dbxml = 'Release'; Geos = 'Release64'; Gd = 'Release64'; Json = 'Release' }
        }
        $dllDirs.Add((Join-Path $oem "ACE\ACE_wrappers\lib64\$($oemConfig.Ace)"))
        $dllDirs.Add((Join-Path $oem "dbxml\bin64\$($oemConfig.Dbxml)"))
        $dllDirs.Add((Join-Path $oem "geos\VisualStudio\$($oemConfig.Geos)"))
        $dllDirs.Add((Join-Path $oem "gd\build\win32\gd\$($oemConfig.Gd)"))
        $dllDirs.Add((Join-Path $oem "jsoncpp\lib64\$($oemConfig.Json)"))
    }
    $dllDirs.Add($fdoBin)

    $existing = @($dllDirs | Where-Object { Test-Path -LiteralPath $_ -PathType Container } | Select-Object -Unique)
    if ($existing.Count -gt 0) {
        $env:PATH = ($existing -join ';') + ';' + $env:PATH
    }
}

# --- Result detection ------------------------------------------------------
# The test module runs under Catch2 v2, which ends a run with exactly one
# summary, in one of two shapes:
#   success: "All tests passed (N assertions in M test cases)"
#   failure: "test cases:   603 |   600 passed |   3 failed"
#            "assertions: 48839 | 48836 passed |   3 failed"
# The exit code is the primary signal (MgTestCommand turns a negative result
# positive and Catch2 returns the failed-assertion count), but the summary is
# read as well so a run that reports failures while exiting 0 is not reported
# as a pass.
$CatchSuccessRegex = 'All tests passed \((?<assertions>\d+) assertions? in (?<cases>\d+) test cases?\)'
$CatchCaseRegex = '(?m)^\s*test cases:\s*(?<cases>\d+)\s*\|(?<rest>.*)$'
$CatchFailedRegex = '(?m)^\s*(?:test cases|assertions):\s*\d+\s*\|.*?\b(?<n>[1-9]\d*) failed'

function Get-SkipReason {
    param([pscustomobject] $Parts)

    if (-not (Test-Path -LiteralPath $Parts.WorkDir -PathType Container)) {
        return "working directory not found: $($Parts.WorkDir)"
    }
    if (-not (Test-Path -LiteralPath $Parts.Exe -PathType Leaf)) {
        return "executable not found: $($Parts.Exe) (build this $Configuration tree first)"
    }
    if (-not (Test-Path -LiteralPath $Parts.TestData -PathType Container)) {
        if ($BuildSystem -eq 'CMake') {
            return "test data directory not found: $($Parts.TestData) (reconfigure the CMake build so it copies MgDev\UnitTest\TestData)"
        }
        return "test data directory not found: $($Parts.TestData) (rebuild the server so PostBuild stages MgDev\UnitTest\TestData)"
    }
    return $null
}

function Get-CatchOutcome {
    param([string] $LogPath, [int] $ExitCode)

    $zeroTests = $false
    $logFailures = $false
    $cases = 0
    if (Test-Path -LiteralPath $LogPath -PathType Leaf) {
        $logText = Get-Content -LiteralPath $LogPath -Raw

        $success = [regex]::Match($logText, $CatchSuccessRegex)
        if ($success.Success) {
            $cases = [int] $success.Groups['cases'].Value
        }
        else {
            $caseInfo = [regex]::Match($logText, $CatchCaseRegex)
            if ($caseInfo.Success) { $cases = [int] $caseInfo.Groups['cases'].Value }
        }

        $zeroTests = ($cases -eq 0)
        $logFailures = ($ExitCode -eq 0) -and [regex]::IsMatch($logText, $CatchFailedRegex)
    }

    return [pscustomobject]@{
        Cases       = $cases
        ZeroTests   = $zeroTests
        LogFailures = $logFailures
    }
}

function Invoke-TestRun {
    param([pscustomobject] $Parts)

    $label = $Parts.Label
    $skipReason = Get-SkipReason -Parts $Parts
    if ($skipReason) {
        Write-Warning "[$label] SKIPPED: $skipReason"
        return [pscustomobject]@{ Name = $label; ExitCode = $null; Skipped = $true; Duration = $null; ZeroTests = $false; LogFailures = $false; Cases = 0 }
    }

    Write-Host ''
    Write-Host "=== $label [$Configuration] ===" -ForegroundColor Cyan
    Write-Host "  WorkDir : $($Parts.WorkDir)"
    Write-Host "  Command : $($Parts.Exe) $($Parts.Args -join ' ')"
    Write-Host "  Log     : $($Parts.Log)"

    # A previous run's log would otherwise still hold its failures when the
    # scan below reads the file.
    Remove-Item -LiteralPath $Parts.Log -Force -ErrorAction SilentlyContinue

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    Push-Location -LiteralPath $Parts.WorkDir
    try {
        & $Parts.Exe @($Parts.Args) 2>&1 | Tee-Object -FilePath $Parts.Log | Out-Host
        $code = $LASTEXITCODE
    }
    finally {
        Pop-Location
    }
    $stopwatch.Stop()
    $duration = $stopwatch.Elapsed

    $color = if ($code -eq 0) { 'Green' } else { 'Red' }
    Write-Host "  Exit    : $code" -ForegroundColor $color
    Write-Host "  Elapsed : $(Format-Elapsed -Elapsed $duration)"

    $outcome = Get-CatchOutcome -LogPath $Parts.Log -ExitCode $code
    if ($outcome.ZeroTests) {
        Write-Warning "[$label] the run reported no test cases, so nothing was actually verified."
    }
    if ($outcome.LogFailures) {
        Write-Warning "[$label] the log reports failing test cases but the executable exited 0."
    }

    return [pscustomobject]@{
        Name        = $label
        ExitCode    = $code
        Skipped     = $false
        Duration    = $duration
        ZeroTests   = $outcome.ZeroTests
        LogFailures = $outcome.LogFailures
        Cases       = $outcome.Cases
    }
}

function Invoke-SuiteChunk {
    param([string] $Name)

    return Invoke-TestRun -Parts (Get-CommandParts -Name $Name)
}

# --- Entry point -----------------------------------------------------------
if ($List) {
    Write-Host "Available MapGuide test scopes (Configuration: $Configuration, BuildSystem: $BuildSystem)" -ForegroundColor Cyan
    if ($BuildSystem -eq 'CMake') {
        Write-Host "  Build tree: $CMakeRoot"
    }
    foreach ($key in $TestTable.Keys) {
        $parts = Get-CommandParts -Name ([string] $key)
        $def = $TestTable[$key]
        Write-Host ("  {0,-18} {1} {2}" -f $key, $parts.Exe, ($parts.Args -join ' '))
        Write-Host ("  {0,-18} covers {1} ({2})" -f '', $def.Covers, $def.Source) -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host "Pseudo-name: All (every scope). A scope is a Catch2 tag, so the finest"
    Write-Host "granularity is one test source file; tag expressions are not supported (see -Test)."
    Write-Host "By default the selected scopes run in one mgserver process (test a,b,...);"
    Write-Host "-PerScope runs each scope in its own process and log."
    return
}

$testsToRun = Resolve-TestNames -Requested $Test
if (-not $testsToRun) {
    Write-Warning 'Nothing to run (no matching test scopes).'
    exit 0
}

# The server owns the site and the repository for the duration of a run, so a
# second instance already running would make every suite fail for the wrong
# reason. Report it rather than working around it.
$running = @(Get-Process -Name 'mgserver' -ErrorAction SilentlyContinue)
if ($running.Count -gt 0) {
    Write-Warning ("A MapGuide server is already running (process id {0}). Stop it and re-run: the tests start and stop their own server." -f (($running | ForEach-Object { $_.Id }) -join ', '))
    exit 2
}

if (-not (Test-Path -LiteralPath $LogRoot -PathType Container)) {
    New-Item -ItemType Directory -Path $LogRoot -Force | Out-Null
}

$runMode = if ($PerScope) { 'separate processes' } else { 'one process' }
Write-Host "Running $($testsToRun.Count) scope(s) in $runMode against $Configuration ($BuildSystem build) at:" -ForegroundColor Cyan
Write-Host "  $((Get-TestBuildPaths).Display)"

if ($BuildSystem -eq 'CMake') {
    Initialize-CMakeTestEnvironment
}
Test-TestModuleAge -Parts (Get-RunParts -Names $testsToRun)

$totalStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$results = if ($PerScope) {
    foreach ($name in $testsToRun) {
        Invoke-SuiteChunk -Name $name
    }
}
else {
    Invoke-TestRun -Parts (Get-RunParts -Names $testsToRun)
}
$totalStopwatch.Stop()

Write-Host ''
Write-Host '=== Summary ===' -ForegroundColor Cyan
foreach ($r in $results) {
    $elapsedText = if ($null -ne $r.Duration) { ' [' + (Format-Elapsed -Elapsed $r.Duration) + ']' } else { '' }
    if ($r.Skipped) {
        Write-Host ("  {0,-18} SKIPPED" -f $r.Name) -ForegroundColor Yellow
    }
    elseif ($r.ZeroTests) {
        Write-Host ("  {0,-18} FAILED (no test cases ran){1}" -f $r.Name, $elapsedText) -ForegroundColor Red
    }
    elseif ($r.LogFailures) {
        Write-Host ("  {0,-18} FAILED (log reports failures; exit 0){1}" -f $r.Name, $elapsedText) -ForegroundColor Red
    }
    elseif ($r.ExitCode -eq 0) {
        Write-Host ("  {0,-18} OK ({1} test cases){2}" -f $r.Name, $r.Cases, $elapsedText) -ForegroundColor Green
    }
    else {
        Write-Host ("  {0,-18} FAILED (exit {1}){2}" -f $r.Name, $r.ExitCode, $elapsedText) -ForegroundColor Red
    }
}

Write-Host ''
Write-Host ("  Total elapsed: {0}" -f (Format-Elapsed -Elapsed $totalStopwatch.Elapsed)) -ForegroundColor Cyan

$failed = @($results | Where-Object { -not $_.Skipped -and (($_.ExitCode -ne 0) -or $_.ZeroTests -or $_.LogFailures) })
if ($failed.Count -gt 0) {
    exit 1
}
exit 0
