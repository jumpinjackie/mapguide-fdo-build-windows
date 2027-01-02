# Agent Instructions for mapguide-fdo-build-windows

## Overview

This repository is a Windows build and test environment for MapGuide Open Source 4.0 and Feature Data
Objects (FDO) 4.2. It is a **virtual monorepo**: it orchestrates the build of two externally-versioned
source trees (Subversion working copies, not submodules) plus the MapGuide installer tooling, using
batch wrappers around each tree's own build system, and it carries unified FDO and MapGuide test
runners. Everything runs on the host with MSVC — there are no containers, and only x64 is supported.

Read [Memory management](#memory-management) before writing FDO or MapGuide code. Nearly every defect
an agent introduced in the sibling Linux repo
([mapguide-fdo-docker-build](https://github.com/jumpinjackie/mapguide-fdo-docker-build)) was a **lost
counted reference**, and the rules that prevent them are identical on both platforms — the code is the
same code. [CPP_STYLE.md](./CPP_STYLE.md) is the ownership contract;
[docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md) is the catalog of real leaks, the shapes they
take, and how each one was found.

## Current cycle

**API/ABI mode: `freeze`** — FDO upstream; mirrors the sibling
[mapguide-fdo-docker-build](https://github.com/jumpinjackie/mapguide-fdo-docker-build), which owns the
mode because both repos build the same FDO sources. Rules for each mode:
[Policy gate](#policy-gate-which-mode-are-we-in).

## Repository model

### Durable vs. generated content

Durable content (edited and committed to git):

- `README.md` — requirements, the thirdparty layout, the build sequence
- `*.bat` — the build wrappers and their flag handling
- `Run-FdoTests.ps1` — the FDO unit-test runner, including its suite table
- `Run-MgTests.ps1` — the MapGuide server test runner, including its scope table
- `Run-WebTests.ps1` — the MapGuide web-tier and API binding test runner
- `Bump-Version.ps1` — the product version baseline for both trees
- `revnum.pl` — SVN revision extractor used by `mapguide_*_setup.bat`
- `*Init.txt` — the init files the database-backed suites need
- `docs/**` — the memory-leak catalog
- `AGENTS.md`, `CPP_STYLE.md` — this file and the C++/ownership rules

Generated content (never hand-edited; gitignored — see `.gitignore`):

- `fdo-dbg/`, `fdo-rel/` — the two SVN checkouts of the FDO tree (Debug and Release)
- `MgDev/`, `Installer/`, `MgInstantSetup/` — the SVN checkouts of the MapGuide trees
- `fdo_rdbms_thirdparty/` — MySQL, PostgreSQL and Oracle client headers and libraries (supplied by hand)
- `fdo-build/`, `mg-install/`, `mgcommon/` — build and packaging output
- `testlogs/` — the runner's tee'd logs
- `mapguide_4*_revision.txt` — stamped by `mapguide_*_setup.bat`

When a build flag has to change, change the wrapper `.bat` that owns it. `fdo_dbg.bat`/`fdo_rel.bat`
set the thirdparty environment variables, then parse and forward options to the tree's own `build.bat`;
`mapguide_dbg.bat`/`mapguide_rel.bat` set up the MSVC environment, then forward options to `MgDev`'s
`build.bat` and decide which of its phases (install, installer preparation) a component selection
implies. A build run by hand with different flags is not reproducible for the next agent.

### Source trees

| Path | Product | SVN branch |
|---|---|---|
| `fdo-dbg` | FDO (Debug tree) | `branches/4.2` |
| `fdo-rel` | FDO (Release tree; a second checkout, or a copy of the first) | `branches/4.2` |
| `MgDev` | MapGuide Open Source | `branches/4.0/MgDev` |
| `Installer` | MapGuide installer | `trunk/Installer` |
| `MgInstantSetup` | InstantSetup bundle | `trunk/Tools/MgInstantSetup` |

Rules for working with the source trees:

- You may edit files under `MgDev` and the FDO trees, but you must **never commit changes upstream**.
  Do not run `svn commit`, or any svn command that writes to the repository. `svn update` / `svn info`
  are fine.
- `MgDev\Oem\FDO` is a **staging copy** written by `mapguide_*_setup.bat` out of
  `fdo-build\{dbg64,rel64}\Fdo`: `Inc` (shared, config-neutral), `Lib` → `Oem\FDO\Lib64\{Debug64,Release64}`
  and `Bin` → `Oem\FDO\Bin\{Debug64,Release64}`. Each setup run replaces only its own configuration's
  folders, so both configurations stay staged and buildable from one `MgDev` tree. It is still a
  **staging copy**: never edit it, and never treat it as a source tree.
- The two configurations are separated throughout — `Oem\FDO\Lib64\{Debug64,Release64}` for the FDO
  import libs, `MgDev\{Debug64,Release64}` for the build output, `mg-install\{dbg64,rel64}` for the
  installations — so one `MgDev` working copy holds both and they can be built in either order. They
  are still built **one at a time, never concurrently**: what the two share is the build environment
  rather than the outputs — `setenvironment64.bat` rewrites the single `MgDev\nuget.config` from that
  configuration's variant, `packages\Installed` is one NuGet global-package folder for both, and the
  installer preparation step rewrites
  `Bindings\src\Managed\DotNet\MapViewerStub\MapViewerStub.csproj`. The two FDO trees are likewise one
  configuration each.
- Both source trees that name that directory are gitignored. The dual-config FDO SDK layout
  (`Oem\FDO\Lib64\$(Configuration)64` in the `.vcxproj` files that link FDO plus `MG_FDO_LIB` in
  `setenvironment64.bat`, and `FdoRegUtil.vcxproj` in the installer) is in the MapGuide and Installer
  histories as r10243 and r10244, and the two Windows-only build fixes the `GwsQueryEngine` test scope
  needs — `<windows.h>` in place of `<winbase.h>` in `GwsThreads.h`, and `FDOCommon.lib` in
  `UnitTesting.vcxproj` — are r10254.
- Both source trees are C++11 (the same sources build under the CMake-based Linux build in the sibling
  repo, which pins `CMAKE_CXX_STANDARD 11`), so do not introduce newer language features.
- A fix made in the sibling repo's FDO working copies reaches this repo by `svn update`, once it has been
  committed upstream — the normal case. While a fix is still uncommitted there, mirror it by reproducing
  the same edit in each FDO tree (`fdo-dbg` **and** `fdo-rel`) rather than by writing it twice.

### Source of truth and history

- The **local SVN working copies are the only source of truth**: `fdo-dbg`/`fdo-rel` for FDO
  (`https://svn.osgeo.org/fdo/branches/4.2`) and `MgDev` for MapGuide
  (`https://svn.osgeo.org/mapguide/branches/4.0/MgDev`). Search and read them in place (grep, glob,
  LSP); the Debug copy is enough for reading code.
- **Transient transfer artifacts are not documentation.** An artifact that exists only to move an
  uncommitted change between the Linux and Windows build environments must not be named or linked from
  `README.md`, this file, `CPP_STYLE.md`, `docs/**`, or any other durable documentation. Describe the
  change itself, and cite the revision once it is committed.
- The GitHub repositories `jumpinjackie/fdo` and `jumpinjackie/fdo_cmake` are **unofficial by-products
  of abandoned SVN→Git experiments**. They are not authoritative, may be stale or divergent, and must
  **not** be used as a point of reference or cited for behavior, capabilities or history.
- For history, query the working copy with the read-only SVN commands instead of any mirror:
  `svn log [-l N] [-r REV] path`, `svn blame`, `svn diff -r A:B`, `svn cat -r REV path`, `svn info`.
  Never `svn commit` (see the commit rule above).

### Commit messages: one scope per repository

A single change set can span two version control systems with two independent histories — this git
repository, and the SVN working copies inside it — so a commit message is written for one of them and
must **not** mention files the other one owns:

| The changed files are under | They are committed to | The message covers |
|-----------------------------|-----------------------|--------------------|
| `fdo-dbg/`, `fdo-rel/`, `MgDev/`, `Installer/`, `MgInstantSetup/` | the SVN working copy | only those paths |
| anything else git tracks — `README.md`, `*.bat`, `Run-FdoTests.ps1`, `Run-MgTests.ps1`, `revnum.pl`, `*Init.txt`, `docs/**`, `AGENTS.md`, `CPP_STYLE.md` | this git repository | only those paths |

- An **SVN** commit message describes **only** what `svn status` / `svn diff` report inside that one
  working copy. Run `svn diff --summarize` from the working copy root before writing a word of the
  message, and cover every path it lists. Do not add a section for a path that is not on that list — a
  `Docs:` bullet for `docs/`, or a `Runner:` bullet for `Run-FdoTests.ps1`, is wrong even when those
  files are part of the same piece of work.
- The converse holds: a **git** commit message must not describe edits under the SVN trees above. Those
  paths are gitignored, so git has no record of them and they are not part of any commit you can make
  here — they are committed with `svn commit` once the user has reviewed the diff.
- The git-tracked files most often mistaken for source-tree content are `docs/fdo-memory-leaks.md`,
  which records fixes made in the FDO trees, and `Run-FdoTests.ps1`, whose suite table is edited
  alongside them. Both are committed to git, so neither belongs in an SVN commit message. The same
  applies to `Run-MgTests.ps1`, whose scope table is edited alongside the MapGuide tests it runs.
- Verification evidence — the suites and configurations a change was tested with, and the before/after
  test and leak totals — is a claim about the change rather than a file, and is always welcome in the
  message. Take the subject and body conventions from that history's own recent messages (`svn log` for
  the working copy), including how tickets are cited (`#<ticket>`, `Fixes #<ticket>`).
- **Every change under `fdo-dbg/`, `fdo-rel/`, `MgDev/`, `Installer/` or `MgInstantSetup/` ends with
  its SVN commit message.** The final response of the task must include a ready-to-paste commit
  message for that working copy, whether or not the user asked for one — the user commits, the agent
  never does. Write it after the last edit and validation run, from `svn diff --summarize` in the
  working copy root, covering every path it lists and nothing else.

## Requirements

See [README.md](./README.md) for the full list — SWIG 4.3.1 with `SWIG_DIR` set, Java 8 with
`JAVA_HOME`, Apache Ant with `ANT_HOME`, Visual Studio 2022/2026 (MSVC 2019 toolset), 7-zip and Perl on
the `PATH`, WiX, docfx, Python 3 with Sphinx — and for the required `fdo_rdbms_thirdparty` layout
(MySQL client headers/libs, Oracle Instant Client 12c, PostgreSQL headers/libs).

`fdo_dbg.bat`/`fdo_rel.bat` derive `FDOORACLE`, `FDOMYSQL` and `FDOPOSTGRESQL` from
`fdo_rdbms_thirdparty` themselves; the individual suite runners need those variables already set if
they are invoked directly.

## Common workflows

### Build FDO

```
fdo_dbg.bat                 REM Debug tree  -> fdo-build\dbg64
fdo_rel.bat                 REM Release tree -> fdo-build\rel64
```

Both wrappers accept the tree's own options, most usefully `-w=<component>` to build a subset
(`-w=fdo`, `-w=mysql`, `-w=postgresql`, ...), `-ntp` to skip the third-party build for a faster
incremental rebuild, and `-h` for the exhaustive list:

```
fdo_rel.bat -ntp -w=postgresql      REM just the PostgreSQL (PostGIS) provider + unit tests
```

### Build MapGuide

```
mapguide_dbg_setup.bat      REM stage FDO + stamp versions, then:
mapguide_dbg.bat
```

`mapguide_rel_setup.bat` / `mapguide_rel.bat` are the Release equivalents (`mg-install\rel64`). The
setup step must be re-run after every FDO build, because it is what copies the FDO SDK into
`MgDev\Oem\FDO`; it stages only its own configuration (`Lib64\Debug64` or `Lib64\Release64`) and leaves
the other in place, so both configurations can be built and tested from one `MgDev` checkout.
`BUILD_INSTALLER=1` and `BUILD_INSTANTSETUP=1` add the installer and InstantSetup bundles;
`MG_RELEASE_LABEL` sets the release label (default `Trunk`). The server install step does not copy the
server's runtime folders out of the build output, where the test suites and any hand-run server have
written session data files, site and library database files, tile caches and logs: it creates
`Server\Repositories` (`Library\DataFiles`, `Session\DataFiles`, `Site`, `TileCache`), `Logs`,
`Packages` and `Temp` empty, as an installation has them and as the server expects them on its first
start. `mapguide_rel.bat` also deletes an existing InstantSetup archive before writing the new one,
because 7-Zip's add mode keeps entries the staged tree no longer has. Neither wrapper will package a
staged installation that contains `Server\bin\systemcredential`: that file is the internal
server-to-server credential, which the installer generates on the target machine, so a copy from the
build machine must not be bundled.

Both wrappers accept the tree's own options, most usefully `-w=<component>` to build a subset
(`-w=server`, `-w=web`, `-w=bindings`, ...) and `-h` for the exhaustive list. A component other than
`all`/`allnodoc` also skips the installer preparation step, because that step packages a complete
installation and a partial one is not a valid input for it; `oem`, `bindings` and `portable` are
build-only and skip the installation step as well, because the tree's own `build.bat` has no install
path for them:

```
mapguide_rel.bat -w=server      REM just the server tree, which the tests exercise
```

`-w=server` is the MapGuide counterpart of `fdo_rel.bat -ntp -w=<component>`: it is the whole
edit/build/test loop for server code, and it is what makes that loop short — about a minute when
incremental, against the full build that also builds and installs the web tier, the bindings,
mg-portable, the documentation and the installer. What `-w=server` does **not** do is build the OEM
libraries (ACE, Xerces, dbxml, CS-Map): that is the `-w=oem` selection, and the tree's `build.bat`
goes straight to the server solution for `server`. A full build (the default) builds OEM first, which
is why `-w=server` works on a tree that has been fully built; after a fresh checkout, or for the other
configuration, build the OEM libraries for that configuration once first:

```
mapguide_dbg.bat -w=oem         REM once per configuration: ACE/Xerces/dbxml in Debug, CS-Map
mapguide_dbg.bat -w=server      REM then the per-change loop
```

### Test

```
.\Run-FdoTests.ps1 -List                         REM show the suites and the command each would run
.\Run-FdoTests.ps1 -Test Sqlite                  REM one suite, Debug tree
.\Run-FdoTests.ps1 -Configuration Release -Test Gdal, Ogr, Wms
.\Run-FdoTests.ps1 -Test Odbc                    REM all ODBC sub-suites
.\Run-FdoTests.ps1 -Test SqlServerSpatial -Fixture FdoSelectTest   REM one fixture, not the whole suite
```

- `-Configuration` selects the tree (`Debug` → `fdo-dbg`, `Release` → `fdo-rel`); the default is
  `Debug`.
- `-BuildSystem CMake` (with `-Configuration`) runs the suites from the CMake build tree
  (`fdo-cmake-build\{dbg64,rel64}`, the `fdo-build\windows-<debug|release>` preset tree, or
  `-CMakeBuildDir <dir>`) instead of the legacy in-tree `Bin\Win64\<Config>` output. The suites run
  from their CMake binary directories with the executable in the `<Configuration>` subdirectory, and
  `TestData`, the SDF golden masters, the SHP cleanup script and `MSTest.mdb`/`Lidar.mdb` are restored
  from the `fdo-dbg`/`fdo-rel` source tree. The default remains `Legacy`.
- `-Test` takes one or more suite names (case-insensitive): `FdoCore`, `Gdal`, `MySql`, `OdbcAccess`,
  `OdbcDbase`, `OdbcExcel`, `OdbcMySql`, `OdbcOracle`, `OdbcSqlServer`, `OdbcText`, `Ogr`, `PostGis`,
  `Sdf`, `Shp`, `Sqlite`, `SqlServerSpatial`, `Wfs`, `Wms`, plus the pseudo-names `All` (the default)
  and `Odbc`.
- Each suite's combined output is streamed and tee'd to `testlogs\<Log>` (`Dbg64_UnitTestSQLite.txt`
  and so on). The script exits non-zero if any suite failed, and reports `SKIPPED` when the working
  directory or the executable is missing — a skipped suite is a build that has not been done, not a
  pass.
- A suite is judged first by its exit code, with the tee'd log as a second signal: if the log reports
  CppUnit failures (`!!!FAILURES!!!` or `Failures !!!`) while the executable exited 0, the suite is
  reported as `FAILED` rather than `OK`. That covers an executable which does not propagate CppUnit's
  result to its exit code — the GDAL provider's did not.
- The suites that need a database read their connection details from the matching `*Init.txt` next to
  this file; the runner passes it as `initfiletest=...`.
- `Wfs` and `Wms` are the other way round: `WfsServices.txt`/`WmsServices.txt` is a **list of live services**,
  not a set of credentials, and it is optional. The `WfsServiceTests`/`WmsServiceTests` fixtures check
  every service it names (connect, `DescribeSchema`, `GetSpatialContexts`, and for WFS
  `GetSchemaNames`/`GetClassNames`, for WMS a one-layer `GetMap` read) and **skip** when it names none,
  so the shipped comments-only files contact nothing and cannot fail. A new endpoint is a line in that
  file, never a new test case.
- **Prefer a single fixture over the whole suite while iterating.** `-Fixture <registry>` (with exactly
  one `-Test` suite) runs only the named CppUnit registries, e.g.
  `.\Run-FdoTests.ps1 -Test SqlServerSpatial -Fixture FdoSelectTest` — about a minute, versus the
  ~24 min the full suite takes. The registry name is the class's `CPPUNIT_TEST_SUITE_NAMED_REGISTRATION` name
  (`FdoSelectTest`, `FdoFilterTest`, `SelectTests`, ...); a name that matches nothing runs zero tests,
  which the runner reports as a failure rather than a false pass.
  `.\Run-FdoTests.ps1 -List` prints each suite's `WorkDir` and executable for hand-runs.

WFS and WMS have a data-driven path for live services: `WfsServiceTests`/`WmsServiceTests` contact only
the services `WfsServices.txt`/`WmsServices.txt` names, and those files ship with every entry commented out, so
the fixtures skip and cannot fail. The older cases in those suites still name their servers in source,
which is why the suites can still fail for a reason outside the provider; moving a case onto the list
is the fix, and an endpoint that goes offline is deleted from the file rather than worked around in a
test.

### Test MapGuide

```
.\Run-MgTests.ps1 -List                          REM show the scopes and the command each would run
.\Run-MgTests.ps1 -Test Misc                     REM one scope, Release tree
.\Run-MgTests.ps1 -Configuration Debug -Test FeatureService
.\Run-MgTests.ps1 -Test Geometry, MdfModel       REM both scopes, one server process
.\Run-MgTests.ps1 -PerScope -Test Geometry, MdfModel   REM one server process per scope
```

- The MapGuide tests are not CppUnit executables of their own. They are the `MgUnitTesting.dll` module
  that `mgserver.exe` loads through its own `test` command (Catch2 v2), so every run costs a server
  start and stop and nothing has to be installed, configured or left running:
  `mgserver test <scope>[,<scope>...]`. The argument is one scope or a comma- or semicolon-delimited
  list of them, and the whole list runs in the one server process.
- A **scope** is a Catch2 tag registered by one file under `MgDev\Server\src\UnitTesting`, so the
  finest granularity available is that file — there is no `-Fixture` equivalent. `-List` prints each
  scope with the test source file and the product area it covers, and the table at the end of this
  section is the same mapping.
- `-Configuration` selects the tree (`Release` → `MgDev\Server\bin\Release64`, `Debug` →
  `MgDev\Server\bin\Debug64`). The default is `Release`, unlike the FDO runner, because Release is the
  configuration that is normally built here; a Debug pass does not validate Release and vice versa.
- `-BuildSystem CMake` runs the scopes against a CMake build tree instead
  (`mg-cmake-build\{rel64,dbg64}`, the `mgdev-build-windows-v142-<release|debug>[-vs2026]` preset tree, or
  `-CMakeBuildDir <dir>`), from `<build>\Server\src\Core\<Configuration>` beside `UnitTestFiles`. The
  runner links the staged FDO runtime and the CMake-built CS-Map dictionaries the server expects
  beside the binary and prepends the product, OEM and FDO DLL directories to `PATH`. When the build
  tree was configured with `MG_USE_VCPKG=ON`, it prepends the matching vcpkg triplet `bin` (or
  `debug\bin`) directory and the Oem DBXML runtime directory instead of the legacy ACE/GEOS/GD/JsonCpp
  directories. `Run-WebTests.ps1` accepts the same switch. The default remains `Legacy`.
- A Debug run needs the Debug FDO SDK staged first, because `mapguide_dbg_setup.bat` stages
  `fdo-build\dbg64\Fdo` into `MgDev\Oem\FDO\Lib64\Debug64` and `MgDev\Oem\FDO\Bin\Debug64`, and those
  folders do not exist until `fdo_dbg.bat` has been run. With the Debug FDO never staged,
  `-Configuration Debug` reports `SKIPPED`, which is the intended signal rather than a failure; staging
  Debug leaves the Release staging in place. A Debug tree that has never been built also needs its OEM
  libraries first (`mapguide_dbg.bat -w=oem`), or the server solution fails to link `ACEd.lib` and
  `xerces-c_3mgD.lib`.
- By default the selected scopes are passed to a single `mgserver` run (`test a,b,...`), so a
  multi-scope run starts the server once; `-PerScope` restores one process per scope for a per-scope
  verdict and log. Output is streamed and tee'd to `testlogs\MgRel64_<Scope>.txt` /
  `testlogs\MgDbg64_<Scope>.txt` for a single scope, `..._All.txt` for all scopes, and
  `..._<First>_and_<N-1>_more.txt` for a subset. The script exits non-zero if the run failed and
  reports `SKIPPED` when the executable or the staged test data is missing — a skipped run is a build
  that has not been done, not a pass. If a MapGuide server is already running it refuses to start
  (`exit 2`) instead of letting every scope fail for the wrong reason.
- The test data comes from `MgDev\UnitTest\TestData` and is staged to `MgDev\Server\bin\UnitTestFiles`
  by the server build's own PostBuild step; the suites read it as `../UnitTestFiles` relative to the
  server's working directory, which is why the runner works from the build output and does not need
  `MgDev\UnitTest\run_server_tests.bat` (that script exists for a *configured installation* and is used
  by the web-tier and mapagent suites, not by this loop).
- A run that executed **no** test cases is reported as `FAILED`, not as a pass. That is what a stale
  `MgUnitTesting.dll` looks like: `mgserver test list` names every scope the source registers, so a
  binary that predates a newly added test file advertises the scope and then matches none of it. A
  batch run checks the total only, so use `-PerScope` when one scope's own case count is the check.
- **Each scope name must be bare.** `mgserver` splits the argument on commas, semicolons and
  whitespace, brackets each name (`[...]`) and passes the whole set as one Catch2 tag expression;
  `TestServiceFactory::IsRunningSuite()` matches the *unbracketed* suite name when it prepares that
  suite's data, so a Catch2 tag expression — `Misc]~[SlowTests`, which parses and looks like a way to
  skip the slow coordinate-system tests — is split into names that match nothing, runs the tests with
  none of their data prepared and fails them for the wrong reason. Use scope names, and accept their
  whole runtime.
- Iteration cost on the Release tree, measured with the whole server suite green except where
  [Known issues](#known-issues) says otherwise: `Geometry` 1 s, `GwsQueryEngine` 1 s, `Misc` 6 s,
  `RenderingService` 25 s, `FeatureService` 74 s, `CoordinateSystem` 59 s, `TileService` 84 s, every
  scope 5 min.
- A new test belongs to an existing scope: tag its `TEST_CASE` with that suite's tag (e.g. `"[Misc]"`)
  and it runs with the rest of that file's tests. A new *tag* has to be added to the list in
  `MgDev\Server\src\UnitTesting\UnitTesting.cpp` (which is what `mgserver test all` and
  `mgserver test list` enumerate) **and** to the `$TestTable` in `Run-MgTests.ps1`, or `-Test All`
  will not run it.
- There is no automated suite for the web tier, the bindings, mg-portable, Fusion or the installer.
  A change there is validated by building it and exercising it by hand; `MgDev\UnitTest\run_web_tests.bat`
  and the Nightwatch acceptance tests under `MgDev\UnitTest\Acceptance` need a configured installation
  and, for the mapagent suite, node.js.

| Scope | Test source file | Covers |
|---|---|---|
| `CoordinateSystem` | `TestCoordinateSystem.cpp` | `Common\CoordinateSystem` |
| `DrawingService` | `TestDrawingService.cpp` | `Server\Services\Drawing` |
| `FeatureService` | `TestFeatureService.cpp` | `Server\Services\Feature` |
| `Geometry` | `TestGeometry.cpp` | `Common\Geometry` |
| `GwsQueryEngine` | `TestGwsQueryEngine.cpp` | `Server\Gws\GwsQueryEngine` (join algorithms) |
| `KmlService` | `TestKmlService.cpp` | `Server\Services\Kml` |
| `LogManager` | `TestLogManager.cpp` | `Server\Common\LogManager` |
| `MappingService` | `TestMappingService.cpp` | `Server\Services\Mapping` |
| `MdfModel` | `TestMdfModel.cpp` | `Common\MdfModel`, `Common\MdfParser` |
| `Misc` | `TestMisc.cpp` | `Common` (misc), `Server\Services\Resource`, `Server\Services\Site` |
| `Performance` | `TestPerformance.cpp` | server performance checks |
| `RenderingService` | `TestRenderingService.cpp` | `Server\Services\Rendering` |
| `RasterStylization` | `TestRasterStylization.cpp` | `Server\Renderers` (raster) |
| `ResourceService` | `TestResourceService.cpp` | `Server\Services\Resource` |
| `ServerAdminService` | `TestServerAdminService.cpp` | `Server\Services\ServerAdmin` |
| `ServerManager` | `TestServerManager.cpp` | `Server\Core\ServerManager` |
| `ServiceManager` | `TestServiceManager.cpp` | `Server\Core\ServiceManager` |
| `SiteManager` | `TestSiteManager.cpp` | `Server\Core\SiteManager` |
| `SiteService` | `TestSiteService.cpp` | `Server\Services\Site` |
| `Stylization` | `TestStylization.cpp` | `Server\Renderers` (vector stylization helpers) |
| `TileService` | `TestTileService.cpp` | `Server\Services\Tile` |
| `ProfilingService` | `TestProfilingService.cpp` | `Server\Services\Profiling` |
| `TransformMesh` | `TestTransformMesh.cpp` | `Common\Geometry` (transform mesh) |

`Performance` also appears as a tag *inside* `TestRenderingService.cpp`, so running the
`Performance` scope verifies both files' performance-tagged cases.

## Memory management

FDO and MapGuide both use intrusive reference counting with custom smart pointers, and both hide their
destructors, so a leaked reference is *never* reclaimed by anything else. The full contract is in
[CPP_STYLE.md](./CPP_STYLE.md), and it binds every file under the two trees — **test code and test
helpers included**: what a test leaks is exactly as permanent as what a provider leaks, and a suite
that passes says nothing about either. In short:

- `FdoPtr(T*)` **attaches** — it takes over the reference you hand it and does not AddRef. The copy
  constructor and copy-assignment *do* AddRef. So `FdoPtr<T> x = obj->GetX();` is correct (the getter's
  reference is taken over), while `FdoPtr<T> x = obj->GetX(); FDO_SAFE_ADDREF(x.p);` leaks.
- **A borrow stored into another `FdoPtr` is a use-after-free, not a leak.** Assignment from a pointer
  *taken out of* another `FdoPtr` — `.p`, a `dynamic_cast` of it, a member reached through it — attaches
  without AddRef, so the object dies with the `Ptr` it came from and the new holder dangles. It is silent
  at the assignment and faults later, inside whatever destructor next releases the structure the object
  belonged to. `FDO_SAFE_ADDREF` the borrow, or keep the owning `FdoPtr` alive. The over-retain in the
  bullet above is the same rule read the other way.
- Releasing, or walking, a structure whose depth grows with its content takes an explicit worklist, not
  the recursive destructor or a recursive `Process`: a filter tree holds one node per term, so a
  selection of a few thousand features is a few thousand frames. `GetRefCount() == 1` is the test for
  "nothing else owns this child", and it is what makes detaching and deleting it flat safe; release
  anything shared normally.
- Every `Create()`, every `Get*`/`Find*` and `SmartCast<T>()` hands back a reference **you** own:
  `GetItem`, `FindItem`, `GetExtent`, `GetGeometry`, `GetGeometryProperty`, `GetClasses`,
  `GetCharacterSet`, `GetPhysicalSchema`, `GetManager`, `CreateSchemaManager`,
  `FdoFunction::GetArguments`, ...
- `FdoCollection::Add()`, `Insert()` and `SetItem()` AddRef what they are given, so
  `coll->Add(FdoX::Create(...))` loses the `Create()` reference. Give every `Create()` a home:
  `FdoPtr<FdoX> x = FdoX::Create(...); coll->Add(x);`
- Never dereference a counted getter inline (`coll->GetItem(i)->GetName()`,
  `obj->SmartCast<T>()->Foo()`), and never chain them — `schemas->GetItem(0)->GetClasses()->GetItem(n)`
  drops one reference per link. The chained form reads like ordinary member access, which is why it
  keeps coming back: `FdoCollection::GetItem()`, `FdoNamedCollection::GetItem()` and the schema
  manager's own `FdoSmCollection::GetItem()` all end in `FDO_SAFE_ADDREF(m_list[index])`, so the
  reference is the caller's no matter how the collection is owned. In a per-row or per-lookup path the
  leak is multiplied by the workload — ten `fields->GetItem(name)->SetFieldValue(...)` calls in a
  reader's `ReadNext()` leaked 48,844 blocks / 5.5 MB in one 24-test fixture
  ([docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md)). Hold each result in a `Ptr` local, or use
  the owning class's own helper (`FdoSmPhReadWrite::SetString()` is the schema manager's
  look-up-and-release version).
- A counted getter whose result is the **target of a mutating call** is the same lost reference in a
  write's clothing: `insert->GetPropertyValues()->Add(prop)`,
  `update->GetPropertyValues()->Clear()`, `rows->GetItem(0)->SetFieldValue(...)`. The reference the
  getter returned is the caller's whether the call through it reads or writes, so the collection and
  everything it holds stay alive. Hold it first —
  `FdoPtr<FdoPropertyValueCollection> values = insert->GetPropertyValues(); values->Add(prop);`.
- An FDO `Set*` does not consume the reference you pass — it AddRefs or copies it — so a fresh object
  handed straight in keeps the reference it was created with: `cmd->SetFilter(FdoFilter::Parse(text))`
  (one parsed filter), `applySchema->SetFeatureSchema(MakeSchema())` (a whole schema graph),
  `cmd->SetFeatureClassName(FdoIdentifier::Create(name))`. Name the argument:
  `FdoPtr<FdoFilter> f = FdoFilter::Parse(text); cmd->SetFilter(f);`. The **string** overloads are
  different in kind and always safe — `SetFilter(FdoString*)` and `SetFeatureClassName(FdoString*)`
  parse inside the command, so the reference those parses create is the command's own and there is no
  caller reference to lose. Which overload you call therefore decides who owns the object, and the
  interface does not tell you: **read the implementation, and the provider's override of it, before
  writing the call.**
- Child-to-parent and helper-to-owner back-pointers must be **raw**. A counted reference in the
  direction that points *back* at the owner is a cycle, and the owner's destructor can never run to
  break it.
- Containers of raw pointers (`std::map::clear()`, a defaulted destructor) do not release their
  elements.
- Name and release caught exceptions. A `catch (...)` or a nameless `catch (FdoException*)` loses the
  exception and its message buffer, and an exception chained as a cause is AddRef'd by the new
  exception without the creating reference being released. A constructor that throws runs no
  destructor.
- In C provider code, every failure path must free what that path allocated.

`FdoIDisposable::Release()` returns the new reference count ("value for debugging use only"), which
makes it the cheapest leak probe available: print it at teardown and an object that should be gone
shows `1`.

## Finding a leak on Windows

A Debug build is required for all of these; a Release run will not report anything.

1. **Read the code against the rules above first.** Most of the cataloged leaks are lost references
   that are visible on inspection — an unwrapped `Create()`, a chained getter, a raw member pointing
   back at its owner. [docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md#the-recurring-shapes) is
   the checklist.
2. **CRT debug heap.** The Debug configurations link `MultiThreadedDebugDLL` (the debug CRT, `/MDd`
   — see `Utilities\Common\FdoCommon.vcxproj`), so the CRT's own leak check is available. With
   `_CRTDBG_MAP_ALLOC` defined before `<crtdbg.h>` and
   `_CrtSetDbgFlag(_CRTDBG_ALLOC_MEM_DF | _CRTDBG_LEAK_CHECK_DF)` set in the suite's `main` — most
   suites get that `main` from the cppunit test host
   `Thirdparty\cppunit\HostApp\TestMain.cpp`, and the GDAL suite has its own
   (`Providers\GDAL\Src\UnitTest\UnitTest.cpp`) — the Debug CRT dumps every block still allocated at
   exit, with the `new` site's file and line when the allocating translation unit defines it. Expect
   noise: deliberately-live global and singleton state appears in that dump, so compare against a run
   of the *unmodified* tree and only chase the difference. `_CrtMemCheckpoint` / `_CrtMemDifference`
   around a single test pinpoints what that test allocates and keeps, which is the precise version of
   the same idea. Because the dump counts a block that is still *owned* (by a static, by a thread-local
   cache, by an OpenSSL global) exactly like one whose last reference was lost, read
   [docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md#what-the-windows-report-shows-that-is-not-a-leak)
   before chasing anything.

   To turn a record into an allocation stack without a debugger, give `_CrtSetBreakAlloc()` the `{n}`
   the record printed: the CRT raises a breakpoint at that allocation, and a vectored exception
   handler installed with `AddVectoredExceptionHandler` can walk the pending context with `StackWalk64`
   and print symbols from the Debug PDBs. That is how the Windows-only defects in
   [docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md#leaks-that-were-fixed) were attributed — the
   block number is only stable for one binary, so re-read the report from the run you intend to break
   in, and prefer a single fixture to a whole suite.

   The host provides `main` for FdoCore, SDF, SHP, SQLite, OGR, WFS, WMS, KingOracle, ArcSDE and the
   GenericRdbms suites (`UnitTestSQLServerSpatial.exe`, `UnitTestPostGIS.exe`, `UnitTestMySQL.exe`,
   the ODBC ones), and it already sets that flag — but the CRT writes the report to the *debugger's*
   output, so a plain command-line run shows nothing. With `FDO_CRT_LEAK_CHECK=1` in the environment
   the host redirects it to stderr instead, where it lands in the run's console output and in
   `testlogs\<Log>`; the report gives block counts and sizes rather than file/line for code inside the
   provider DLLs, so identify those by size (`sizeof(<type>)`) and use the refcount instrumentation
   below when you need to know *who* holds the object. The GDAL suite's own `main` sets the flag but
   has no such gate, so `FDO_CRT_LEAK_CHECK=1` does nothing for it and its dump is debugger-only.
   `_CRTDBG_MAP_ALLOC` names a file and line only for translation units that define it, and an
   allocation hook installed in the test host fires for that module's debug-allocator calls and not the
   provider's — adding the mapping to the suspect provider TU is what gets that TU named. MSVC has no
   LeakSanitizer, so there is no ASan-style alternative on Windows. See
   [README.md](./README.md#leak-checking-an-fdo-suite-from-the-command-line-fdo_crt_leak_check).

   MapGuide works the same way, through its own gate: `mgserver`'s `main`
   (`Server\src\Core\main.cpp`) sets `_CRTDBG_ALLOC_MEM_DF | _CRTDBG_LEAK_CHECK_DF`, and the Debug
   configurations link `MultiThreadedDebugDLL` (`Server\src\Core\ServerCore.vcxproj`,
   `Server\src\UnitTesting\UnitTesting.vcxproj`), so `mgserver test <scope>` checks the debug heap at
   exit. The flag lives in the debug CRT DLL, so it is process-wide and the dump covers the test module
   and the server DLLs, not just the executable. Nothing in the Server tree redirects the report and
   MapGuide does not define `CATCH_CONFIG_WINDOWS_CRTDBG` (Catch2's own detector), so by default it goes
   to the debugger's output and a plain run shows nothing. With `MG_CRT_LEAK_CHECK=1` in the
   environment `main` sends it to stderr instead, where the runner's tee puts it at the end of
   `testlogs\MgDbg64_<Scope>.txt`:

   ```powershell
   $env:MG_CRT_LEAK_CHECK="1"
   .\Run-MgTests.ps1 -Configuration Debug -Test Misc
   Select-String -Path testlogs\MgDbg64_Misc.txt -Pattern 'Detected memory leaks' -Context 0,40
   ```

   Only Debug reports anything — the Release CRT has no debug heap, so the same variable there yields
   nothing. Each scope is its own process, so a run attributes its leaks to that scope rather than to a
   mixture of suites, but the dump still carries deliberately-live state: `Misc` and `KmlService` each
   report a handful of blocks (~8 KB, one of them ~8.2 KB) on an unmodified tree, so compare against a
   run without your change instead of expecting an empty report. `_CRTDBG_MAP_ALLOC` is defined in
   `main.cpp` and in `Common\MdfModel\stdafx.h` / `Common\MdfParser\stdafx.h`, so blocks allocated from
   those translation units carry a file and line; the rest give size and data only.
3. **Visual Studio's Memory Usage tool** (Debug, native heap snapshots) or **Application Verifier**
   (Basics → Leak) for a second, independent view; **Dr. Memory** (`drmemory -- <exe>`) works for
   runs that cannot use the debug heap.
4. **Reference-count instrumentation** — the technique that produced the hardest fixes, because it
   names the *holder* rather than the allocation. Override `AddRef`/`Release` (plus the constructor
   and destructor) on the suspect class to print `this` and a backtrace, then compare the set of
   constructor addresses with the set of destructor addresses: whatever is created and never
   destroyed is the leaked set, and its event history says whether the reference was *lost* (balanced
   AddRef/Release plus a surviving initial reference) or *retained in a cycle*. Printing the count
   returned by the final `Release()` of a set of objects is the quickest version of this.
5. **MSVC AddressSanitizer** (`/fsanitize=address`, VS 2019 16.9+) does **not** detect leaks —
   `/fsanitize=leak` does not exist on MSVC — but it is worth having when a *leak* fix turns into a
   crash, because a double release is exactly what the `FdoPtr` double-attach trap produces.

Then reason about the report the way the Linux pass did: a record shows the allocating frames, not the
ownership chain, and the two useful questions are *is anything still pointing at it?* (nothing → lost
reference, fix the allocation site) and *is the only thing pointing at it another leaked object?*
(then find the root of that group; the rest usually collapses). Group the records by allocation frame
and by the test that ran, fix in batches, re-run the whole suite, and judge by whole records rather
than small size deltas. Before/after a fix, compare the *sets of record signatures* (the top few
frames of each) rather than the totals: a fix must remove records and add none, and that check is
what catches a change that trades a leak for a worse one. Suites you did not touch must come back
with the same record counts they had before.
[docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md#how-to-read-a-leak-report) has the details and
the case studies.

## Generated parsers: the `.y` files are inputs, but they are inert in this build

The four grammars — `Utilities\Common\Src\Parse\yyConstraint.y`, `Fdo\Unmanaged\Src\Fdo\Parse\yyFilter.y`
and `yyExpression.y`, and `Fdo\Unmanaged\Src\Geometry\Parse\yyFgft.y` — are the inputs to the
`build_parse.bat` pipeline (`bison -y -ldv` plus the `script3`/`script*` sed scripts, which rename the
parser's symbols into the `fdo_constraint_yy`-style namespace and move its globals into the shared
`FdoCommonParse` context). **That pipeline does not run in a normal build here**: every one of the four
custom build steps is marked `ExcludedFromBuild="true"` for all configurations in *both* project
formats (`FdoCommon.vcproj`/`.vcxproj` for the constraint grammar, `Fdo.vcproj`/`.vcxproj` for the
filter and expression grammars, `Geometry.vcproj`/`.vcxproj` for FGF). So:

- The checked-in generated files are the source of truth: `Src\Parse\yy*Win.cpp` (which is what
  `FdoCommon.vcxproj` compiles) and `Inc\Parse\yy*Win.h`. **A grammar change that is not mirrored
  into them does nothing at all.**
- Do not re-enable those custom steps casually. The sed scripts and `Parse.h` are written for **GNU
  Bison 1.875** output — they rewrite that skeleton's globals (`yyss`/`yyvs`/`yychar`/`yylval`/…) into
  the `FdoCommonParse` context members, including the Windows-only fixed-size stack arrays — and a
  current bison (3.x) emits a different skeleton with a parameterless `yyparse` and function-local
  lookahead state, which the pipeline and the callers do not expect. The same is true of the Linux
  copies, which are byacc 1.9 output while distros now ship byacc 2.0.
- So a grammar change is a *hand* change in the generated file(s), keeping the two variants' symbol
  numbers straight (bison numbers this grammar's nonterminals `65`-`82`, byacc `314`-`331`).
  [docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md#generated-parsers-the-y-is-the-input-but-the-generated-file-is-what-compiles)
  has the details, and the `%destructor` work recorded there is the worked example — including why a
  leak in the parser's *error* handling cannot be fixed from `FdoCommonParse::Abort()`.

## Platform notes

- A Win32 `CRITICAL_SECTION` is **recursive**: the owning thread may enter it again. FDO provider code
  in this tree is written against that behavior (the SQLite provider's `CriticalSectionHolder` is
  re-entered by the same thread through the metadata build). A lock that a thread takes twice is free
  here and a deadlock on Linux, where the same shim is a `pthread_mutex_t`; the sibling repo carries
  that shim and the r7133/r7150 history. When adding a lock to provider code, say whether it depends on
  recursion, so the other platform can be kept in step.
- `wchar_t` is 16-bit here and 32-bit on Linux/GCC, and the same sources build on both. Do not bake a
  character width into size or copy arithmetic; use the existing `A2W`/`W2A`/`SLOW` helpers.
- Paths inside the wrappers are relative to the script directory (`%~dp0`), **except** for the
  MapGuide ones: `mapguide_dbg_setup.bat`/`mapguide_rel_setup.bat` write `mapguide_40_revision.txt`
  into `%CD%` and `mapguide_dbg.bat`/`mapguide_rel.bat` read it back from `%CD%`, so those four must be
  run from the repository root or the version stamping silently uses the wrong file (or none).
- MapGuide uses GEOS through its **C API only**: `<geos_c.h>` from `MgDev\Oem\geos\capi`, the C API
  library (`GEOS.lib`/`GEOSd.lib`). Do not include GEOS C++ headers (`<geos/...>`). On Windows the C API
  is compiled into `GEOS.dll`/`GEOSd.dll` by `Oem\geos\VisualStudio\GEOS.vcxproj`, which must keep its
  `capi\geos_c.cpp` and `capi\geos_ts_c.cpp` source files or the DLL exports none of the `GEOS*`
  functions and `Common\Geometry` stops linking.
- Platform initialization is split in the FDO sources and must stay split: GCC builds run
  `__attribute__((constructor))` hooks, Windows uses `DllMain`, and the two live in opposite arms of
  `#ifndef _WIN32`/`#else` in `Fdo.cpp`, `GeometryDll.cpp` and the GenericRdbms providers.
  `__attribute__((visibility(...)))` and friends are GCC/Clang only, so moving one out of its guard
  breaks this build; the hook names are unique because default visibility interposes by link order on
  ELF, so do not "tidy" those either.

## FDO API/ABI compatibility

A provider is a separate DLL that the core loads at runtime, so core and providers have an ABI
relationship even though they ship from one tree. Most changes under the FDO trees cannot affect it —
and knowing which ones can is what makes an "is this a breaking change?" question quick to answer.

### What is actually public

The shipped surface is what `fdo-build\{dbg64,rel64}` produces — the `Inc`/`Lib64`/`Bin` trees that
`mapguide_*_setup.bat` stages into `MgDev\Oem\FDO`. Judge it from the project files rather than from
directory names, because some of it never forms a boundary at all:

- `Utilities\SchemaMgr` is a **static library** in both project formats (`SchemaMgr.vcxproj` →
  `ConfigurationType>StaticLibrary`; the legacy `SchemaMgr.vcproj` is `4`), so it is linked into each
  provider rather than shared. Its headers are a compile-time boundary only and cannot break a binary
  swap.
- `Utilities\TestCommon` is test scaffolding and is not shipped. The provider-internal headers under
  `Providers\**` are not part of the SDK include tree either.

The provider↔core contract is a single symbol, `CreateConnection`, resolved with `GetProcAddress` /
`dlsym` (see `Fdo\Unmanaged\Src\Fdo\ClientServices\ProviderDef.h`). `_load`/`_unload` are not part of
it, and on Windows those hooks do not exist at all — this platform initializes through `DllMain`.

### Same source is not the same ABI

This is the rule that actually bites when swapping DLLs, and it has no Linux counterpart:

- A provider DLL and `FDO.dll` must come from the **same toolset and the same flag flavor**. Mixing
  `/MD` with `/MDd`, or differing `_ITERATOR_DEBUG_LEVEL`, gives link-time mismatch diagnostics where
  the objects are static and mismatched heaps — or worse — across a DLL boundary where they are not.
  Copying a DLL between two configurations of the same source is therefore not a compatibility test.

### Checking a change

1. **Source.** `svn diff -r A:B --summarize` in the FDO tree, then keep only the paths under an `Inc`
   directory. For those, `svn diff -r A:B <paths> | grep -E '^[-+].*virtual'` answers the question that
   matters most: was a virtual function added, removed or reordered?
2. **Layout.** `cl /d1reportSingleClassLayout<Name>` (or `/d1reportAllClassLayout`) prints the real
   member offsets *and* the vtable slot order, which is a stronger check than a `sizeof` probe. Use it
   whenever a class in a shipped header gains, loses or reorders a member.
3. **Exports.** `dumpbin /exports <dll>` — or `llvm-readobj --coff-exports` / `objdump -p` — over the
   old and new build. A removed export is only a break if something imported it, so look for an import
   of it in the DLLs that consume it before reporting one.
4. **Layout-neutral by construction**, and therefore not worth a check: `FdoPtr<T>` holds exactly one
   `T*`, so an `FdoPtr<X>` member becoming a plain `X*` keeps its size, alignment and offset, and
   adding a `static` member function — or an override of a virtual that already exists in a base class
   — does not change the vtable. Adding a **data member** to a class in a shipped header is the change
   that is not safe, and neither is appending a virtual "at the end": that still breaks every provider
   that implements the interface.

### Policy gate: which mode are we in?

The mode is the line in [Current cycle](#current-cycle) at the top of this file. Read it before
touching anything under an `Inc` directory of `fdo-dbg`/`fdo-rel`, before removing or renaming anything
a shipped DLL exports, and state the mode you assumed when you report the change.

- **`freeze`** — the maintenance cycle. The checks above are mandatory for anything that could reach
  the shipped surface, and a change that would break it is escalated, not made: if a task seems to need
  one, stop and ask rather than reformulating the task so that it avoids the question.
- **`additive`** — still shipping, no longer changing shape. New interfaces, new classes and new
  non-virtual members are fine; changing an existing virtual in any way, or a data member of a shipped
  class, is not.
- **`free`** — feature development. Change the surface deliberately, but not silently: name the removed
  or renamed symbols and the changed layouts in the change description. The sibling repo has to land
  the same source change at the same time — `mapguide` consumes the FDO SDK out of
  `fdo-build\{dbg64,rel64}`, so an FDO provider-ABI break invalidates every provider and both products
  must be rebuilt and released together.

An explicit instruction in the task overrides the line for that task only; say which one you followed.

## Code style

- **Documentation and comments are US English** — this applies to every word committed under the
  paths above: the `.md` files (`README.md`, this file, `CPP_STYLE.md`, `docs/**`) and every comment
  (`//` in the C++ trees, `REM` in the batch wrappers, `#` in
  `Run-FdoTests.ps1`, `--` in SQL). Write *behavior*, *initialization*, *optimize*, *catalog*,
  *parameterize*, *summarize*, *normalize*, *analyze* — not *behaviour*, *initialisation*,
  *optimise*, *catalogue*, *parameterise*, *summarise*, *normalise*, *analyse*. Commit messages
  follow the same rule. Two things keep their existing spelling: an **identifier** or quoted string
  (renaming it changes code), and a **quotation from an upstream report** (rewriting it misquotes the
  source).
- **Batch files** — `@echo off`, quote every path (`set "VAR=%~dp0..."`), assert with
  `if errorlevel 1` / `if not exist`, and follow the existing wrappers' `:parse_args` loop for options.
  A wrapper that only sets up an environment or forwards flags should not duplicate the build
  commands of the script it calls.
- **PowerShell** — `Run-FdoTests.ps1` is the model: `[CmdletBinding()]`, a `param` block with
  `ValidateSet`, a data table for the per-suite details, and no interactive prompts so it can run
  unattended.
- **C++** — see [CPP_STYLE.md](./CPP_STYLE.md), which applies to edits under `MgDev` and the FDO trees.
  Its [Comments](./CPP_STYLE.md#comments) rule binds every comment in those trees: describe the
  observable effect, and name no downstream FDO consumer other than MapGuide.

## Validation (definition of done)

- **Script-only changes** — run the change end to end at least once (build or test the smallest thing
  that exercises it) and check `git status` for files the scripts wrote outside the gitignored paths.
- **FDO source-tree changes** — build the affected tree (`fdo_rel.bat -ntp -w=<component>` for a
  provider) and run the affected suite with `.\Run-FdoTests.ps1 -Test <suite>` — or, while iterating, a
  single fixture with `-Fixture <registry>` — in the matching configuration. Report the suite's result
  (`OK (n)`) rather than just "it built".
- **MapGuide source-tree changes (`MgDev`)** — the loop is the same shape:
  `mapguide_rel.bat -w=server` (or `mapguide_dbg.bat -w=server`), then
  `.\Run-MgTests.ps1 -Test <scope>`, where the scope is the one whose test source file covers the
  changed code ([Test MapGuide](#test-mapguide) has the scope-to-source mapping; `-List` prints it
  too). Report the scope's result (`OK (n test cases)`) rather than just "it built". Re-run
  `mapguide_rel_setup.bat` first if the change is in FDO or the FDO SDK was rebuilt, because it is
  what stages `MgDev\Oem\FDO`.
  - A change in a file that no scope covers — the web tier, the bindings, mg-portable, Fusion, the
    installer — has no automated suite here: say which component you built and what you exercised by
    hand instead of implying a test ran.
  - A change that adds or edits a test is validated the same way, and the test has to be running:
    check the scope's reported case count moved (or that `Starting test case: <name>` appears in
    `testlogs\MgRel64_<Scope>.txt`). A test binary that predates the file reports the scope and runs
    nothing, which the runner fails rather than passes; it also warns when `MgUnitTesting.dll` is
    older than the newest test source, so rebuild before believing a green result.
  - MapGuide test code follows the same ownership rules as product code (see
    [Memory management](#memory-management) and [CPP_STYLE.md](./CPP_STYLE.md)), and the debug heap
    check is available: run the scope in Debug with `$env:MG_CRT_LEAK_CHECK="1"` and the CRT dump
    lands at the end of `testlogs\MgDbg64_<Scope>.txt`
    ([Finding a leak on Windows](#finding-a-leak-on-windows)). Compare its block set against a run of
    the same scope without your test — `Misc` and `KmlService` already report a handful of blocks — and
    read the diff for the `Ptr<T>` shapes as well.
- **Release vs Debug** — a Debug pass does not validate the Release build, and here it is weaker
  still: Debug and Release also differ in CRT flavor and `_ITERATOR_DEBUG_LEVEL`, so the two are
  different runtimes, not the same runtime at different speed. Optimization also removes the NULL-`this`
  guards a Debug build keeps (see [CPP_STYLE.md](./CPP_STYLE.md#null-this-optimization-and-release-builds)).
  Because the two configurations are different runtimes, treat the second one as a planned
  pass rather than an afterthought.
- **Shipped-header changes** — check the [current mode](#current-cycle) first, then
  [FDO API/ABI compatibility](#fdo-apiabi-compatibility) for how to tell whether the shipped surface
  actually moved.
- **Test-code changes** — a new or edited test has to be leak-probed, because nothing else here would
  notice: the suite passes either way, and a test that leaks poisons the suite for the next agent.
  Run the affected fixture in Debug with `$env:FDO_CRT_LEAK_CHECK="1"` (recipe:
  [README.md](./README.md#leak-checking-an-fdo-suite-from-the-command-line-fdo_crt_leak_check)), then
  run it again with your test removed — copy the file aside and `svn revert` it — and require the two
  dumps to carry the same record signatures. The CRT prints nothing at all when nothing is still
  alive, so a report that appears only in the first run *is* your test's leak, and a baseline of *no*
  report is normal for a fixture that only reads. Compare like with like — fixture against fixture,
  whole suite against whole suite — because a dump belongs to the process, not to the test, and match
  record *sets* rather than totals: some fixtures (the SDF `MasterTest` one) leak pre-existing blocks.
  Before building, re-read your own diff for the two shapes that keep causing this —
  `X->GetColl()->Add(...)` and `SetX(Create|Parse(...))`. When you restore a reverted file by copy,
  **touch it** (or check that the log's `OK (n tests)` count shows your test ran): the preserved mtime
  can be older than the object file, and MSBuild then silently runs the baseline binary again. Keep the
  backup per provider — restoring from a directory that holds two providers' files with a wildcard
  leaves the other provider's test sources sitting unversioned in the tree — and finish with
  `svn status` on every directory you copied into.
- **Memory-leak fixes** — state which rule above the defect broke, fix it, re-run the affected suite
  in Debug, and say what the leak probe showed before and after (a refcount, a `_CrtMemDifference`
  delta, or the record count). Add a row to [docs/fdo-memory-leaks.md](./docs/fdo-memory-leaks.md) for
  anything new — including leaks you introduced and fixed in your own test code.
- **Locking or ownership changes** — reproduce the failure first, and show the affected suite green
  afterwards. A lock or a back-pointer that only exists for one platform cannot be signed off by
  reading the diff.
- **SVN working-copy changes** — leave the change uncommitted and end the task with a ready-to-paste
  SVN commit message for the changed working copy, as
  [Commit messages: one scope per repository](#commit-messages-one-scope-per-repository) requires.

## Known issues

- MapGuide Debug and Release coexist in one `MgDev` tree (separate FDO staging under
  `Oem\FDO\Lib64` and `Oem\FDO\Bin`, separate `MgDev\{Debug64,Release64}` output), but they cannot be
  built concurrently: run `mapguide_dbg.bat` and `mapguide_rel.bat` one after the other, because
  `nuget.config` and `packages\Installed` are shared ([Repository model](#repository-model)).
  `mapguide_*_setup.bat` must be re-run after every FDO build to refresh that configuration's staging,
  and the installer preparation step is Release-only.
- The MapGuide server suite is not green on an unmodified tree here. Two scopes fail, and both are
  independent of each other:
  - `LogManager` — `EnumerateLogs` (`TestLogManager.cpp:152`, `REQUIRE(logs->Contains(junkNameProp))`)
    and `RenameLog` (`:228`) fail, so the scope ends `test cases: 43 | 41 passed | 2 failed`. It
    reproduces after emptying the server's `Logs` directory and before and after a rebuild, so it is a
    real failure of the code under test rather than leftover state; the cause has not been established.
  - `RasterStylization` — 4 assertions in `Raster grid styling` (`TestRasterStylization.cpp:529`)
    fail. Those tests arrived with the raster-stylization baseline work in r10225, so treat a movement
    in this count as meaningful and the count itself as the current baseline.
  `.\Run-MgTests.ps1 -Test All` therefore exits 1 today; compare scope by scope, not against a
  green/red total.
- A scope that reports `No tests ran` while `mgserver test list` names it means the test binary is
  older than the test source. Rebuild the server; `Run-MgTests.ps1` reports that case as `FAILED`
  rather than as a pass.
- A full `mapguide_*` build mutates a tracked file: the installer preparation step writes
  `PackageReference` entries into `MgDev\Bindings\src\Managed\DotNet\MapViewerStub\MapViewerStub.csproj`,
  so `svn status` in `MgDev` is dirty afterwards and must not be mistaken for a source change. `-w=server`
  skips that step and leaves the working copy alone.
- `Run-MgTests.ps1` cannot select a single test case or filter by tag: a scope is a Catch2 tag and the
  server prepares a suite's data from the bare scope name, so any tag expression runs the tests without
  their data (see [Test MapGuide](#test-mapguide)). It can select several scopes in one server run,
  for example `-Test Geometry, MdfModel`.
- The `WfsServiceTests`/`WmsServiceTests` fixtures query no live server unless `WfsServices.txt`/
  `WmsServices.txt` names one, so they never fail for an environment reason; the older hard-coded cases in
  those suites still can, and an endpoint that goes offline belongs in that file rather than in a test.
- The ODBC sub-suites need their `*Init.txt` files to be correct for the machine, and the Oracle,
  MySQL and PostGIS suites need `fdo_rdbms_thirdparty` populated and the matching environment
  variables set.
- The Microsoft Access (ACE) ODBC driver stops accepting connections part-way through a long-lived
  process (Jet error -1036, "Too many client tasks"). The budget belongs to the ACE engine, so the
  ACE Excel, dBASE and Text drivers share it, and what spends it is connections that overlap — one
  at a time is unlimited. The Access suite is therefore run as one process per fixture, and its
  prefabricated datastore is restored from the pristine copies in the tree before every run — the
  Access Delete fixture removes `EMPLOYEES` rows without putting them back. Both
  behaviors live in the `OdbcAccess` entry of `Run-FdoTests.ps1`, and
  [README.md](./README.md#the-odbc-access-suite-runs-one-fixture-per-process-odbcaccess) has the
  measurements. The FDO-tree part (the registry name `MessageTest` needs to be a chunk on its own,
  and the same note added to the tree's `OpenSourceBuild__README.txt`) is in the FDO tree as r8396
  and r8407.
- No `*Init.txt` here sets `datastore`, so the database-backed suites derive their data store name
  as `fdo_<Windows account>` (`fdo_user` on this machine) and create it on demand. A different
  account, or a recreated database container, therefore starts from an empty data store; the suite
  copes because the connection-info test creates it first (see
  [README.md](./README.md#test-data-stores-are-named-after-the-windows-account-fdo_account); the test
  change is FDO r8389).
- The MapGuide installer requires WiX, and the InstantSetup bundle requires the .NET SDK; neither is
  needed to build or test the C++ trees.
- The GDAL provider's Windows message project has never merged anything but the static RC template, so
  its message table is empty and GDAL error text reaches clients only through the default strings
  compiled into the `NlsMsgGet*` calls. Adding or parameterizing a message in `GRFPMessage.mc`
  (e.g. `GRFP_95_CANNOT_GET_IMAGE_INFO`, `GRFP_111`–`114`) therefore changes nothing in the Windows
  catalog until that project is wired up like the other providers'.
