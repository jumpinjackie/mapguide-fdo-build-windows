<#
.SYNOPSIS
    Establishes a new baseline version for FDO and MapGuide.

.DESCRIPTION
    Bumps the version that the two source trees stamp into their binaries and the
    version the installer registers for the FDO providers.

    FDO has no version script of its own: its version is literal text in the .rc
    files, the StampVer command lines of the .vcxproj/.vcproj files, the provider
    info headers, the managed override assemblies, the providers.xml registries,
    the /usr/local/fdo-4.2.0 install prefix in the build scripts and the CMake
    variables, so this script stamps both FDO working copies (fdo-dbg and
    fdo-rel).

    The list of files that carry the version is captured from the commits that
    bumped FDO's baseline (r7529, "Ticket #926: Update FDO Trunk version to 4.2")
    and checked against the current trees, and it is kept in this script rather
    than discovered at run time: the trees hold ~27,000 versioned text files, and
    searching them on every run is what makes a bump slow. A file in the list
    that no longer exists is skipped, so both trees stay usable even if they have
    drifted. -Scan re-runs the search over the working copies to report any
    carrier the list has missed; it takes about ten seconds per tree, it reads
    the working copy only - no repository access is involved either way, and svn
    is asked only which paths it ignores.

    Either product can be bumped on its own: pass -MapGuideVersion, -FdoVersion
    or both, and a version that is omitted leaves that product where it is.

    MapGuide does have version scripts: MgDev\updateversion.vbs stamps
    Common\ProductVersion.h, the .rc files and the ajax pages, and
    MgDev\stampassemblies.bat stamps the managed assembly versions. This script
    sets the MG_VER_MAJOR/MINOR/BUILD constants that mapguide_<cfg>_setup.bat
    feeds them and then runs those two scripts itself, from the MgDev root, with
    the version it was given - so passing 4.0.1.0 leaves the tree carrying
    4.0.1.0. It does not go through mapguide_<cfg>_setup.bat, because that script
    restamps the tree with the SVN revision as the fourth component; it keeps
    that behaviour for when it is run on its own, as the build's preparation
    step.

    Nothing is rebuilt. Run fdo_rel.bat / fdo_dbg.bat afterwards to produce the
    binaries that carry the new version, then mapguide_rel_setup.bat (again, to
    restage the rebuilt FDO) and mapguide_rel.bat.

    The MapGuide install tree is /usr/local/mapguideopensource-<major>.<minor>.<point>,
    so a bump renames it, and the Linux test harness in MgDev names that tree in
    four places (Bindings\src\Test\Java\build.xml, UnitTest\run_server_tests.sh,
    UnitTest\run_web_tests.sh and prepare_test_pack.sh). Those files now take
    --install-dir or discover the installed tree, so a current working copy has
    nothing for a bump to rewrite; the script checks all four every run and
    rewrites a path that a stale working copy still pins to another version. See
    $MapGuideInstallPathPaths.

    A source-tree script can also carry a version as a *default* rather than a
    path, and those defaults are restamped too. MgDev\cmake_package.sh falls back to a
    literal MapGuide and FDO version when the caller passes neither --mg-ver nor
    --fdo-ver, and lays the deb packages out under the install prefix for it; the
    4.0.1 bump left that default at 4.0.0, the packaging failed, its exit status
    was not checked, and the ubuntu installer was produced with no MapGuide
    packages in it. The Linux build now passes the version and fails its own build
    if the packages carry another one, so a stale default only affects a hand-run
    of the script - which is the run nobody re-checks, hence this second list.
    MgDev\Bindings\setup_linux_native_libs.cmd carries the same kind of default in
    SOVER, which names the versioned Linux libraries it copies into the managed
    packages: the 4.0.1 bump left it at 4.0.0, so every versioned copy missed and
    the NuGet packages shipped without the native libraries their SWIG glue loads.
    That script now stops when a library it was told to stage is missing, so the
    default drifting again fails the setup step rather than shipping the package.
    See $SourceDefaultCarriers.

.PARAMETER MapGuideVersion
    The exact MapGuide version to stamp, e.g. 4.0.1.0. The tree is stamped with
    all four components, so the .rc files, Common\ProductVersion.h and the
    managed assemblies carry exactly this and nothing else. The four wrappers
    take the first three components (their MG_VER_* constants have no fourth),
    which is what a later mapguide_<cfg>_setup.bat turns into
    <version>.<svn-revision> when it restamps the tree for a build. Omit the
    parameter to leave MapGuide where it is and bump FDO alone.

.PARAMETER FdoVersion
    The new FDO version, e.g. 4.2.1.0. Provider names are major.minor only
    (OSGeo.SDF.4.2), so this changes the version and feature-data-objects
    version fields without renaming a provider. Omit it to leave FDO where it is
    and bump MapGuide alone.

.PARAMETER SkipMapGuideStamp
    Only rewrite the MG_VER_* constants; do not stamp the MapGuide tree. The
    binaries then keep the version they carry now.

.PARAMETER Scan
    Also search the FDO working copies for any file that still mentions the
    version the trees carry before this run but is not in the known carrier
    list, and report it. This is the safety net for the list being out of date;
    it reads every text file outside Thirdparty and skips what the working copy
    ignores (build output, generated .rc files), which takes about ten seconds
    per tree, so it is off by default. It also runs on its own, without either
    version, to check the current baseline.

    The MgDev install-path files are checked on every run rather than only under
    -Scan, because they are four files and the check is a regex over each: a path
    pinned to a version this run does not target is reported either way. The
    source-tree version defaults are checked the same way, and a default whose
    literal the script can no longer find is reported rather than skipped.

.EXAMPLE
    .\Bump-Version.ps1 -MapGuideVersion 4.0.1.0 -FdoVersion 4.2.1.0

    Bump both products, then run the MapGuide setup script to stamp the tree.

.EXAMPLE
    .\Bump-Version.ps1 -FdoVersion 4.2.1.0

    Bump FDO only. The captured carrier list in both FDO working copies and the
    installer's FDO_VERSION move; MapGuide and its wrappers are left alone.

.EXAMPLE
    .\Bump-Version.ps1 -MapGuideVersion 4.0.1.0

    Bump MapGuide only: the MG_VER_* constants in the four wrappers, then
    MgDev\updateversion.vbs and MgDev\stampassemblies.bat stamp the tree with
    exactly 4.0.1.0. No FDO file is read.

.EXAMPLE
    .\Bump-Version.ps1 -MapGuideVersion 4.0.1.0 -FdoVersion 4.2.1.0 -WhatIf

    Show what would change without changing it.

.EXAMPLE
    .\Bump-Version.ps1 -FdoVersion 4.2.1.0 -Scan

    Bump FDO, then check that no file outside the known list still carries the
    old version.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Position = 0)]
    [ValidatePattern('^\d+\.\d+\.\d+\.\d+$')]
    [string]$MapGuideVersion,

    [Parameter(Position = 1)]
    [ValidatePattern('^\d+\.\d+\.\d+\.\d+$')]
    [string]$FdoVersion,

    [Alias('SkipMapGuideSetup')]
    [switch]$SkipMapGuideStamp,

    [switch]$Scan
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = $PSScriptRoot
$FdoTrees = @('fdo-dbg', 'fdo-rel')
$MapGuideWrappers = @(
    'mapguide_dbg_setup.bat',
    'mapguide_rel_setup.bat',
    'mapguide_dbg.bat',
    'mapguide_rel.bat'
)
$InstallerWxs = Join-Path $RepoRoot 'Installer\Installers\MapGuide\MapGuide.wxs'

# The files in MgDev that used to name the MapGuide install tree as a literal path.
#
# The tree is /usr/local/mapguideopensource-<major>.<minor>.<point>, so a baseline bump renames it,
# and these four files are the Linux test harness: prepare_test_pack.sh builds the Java runner
# against the install's MapGuideApi.jar (MgDev\Bindings\src\Test\Java\build.xml reads that property
# and the install's lib64 directories), and the two UnitTest\run_*_tests.sh scripts default their
# webconfig, CS-Map dictionary and PHP paths from the same tree. A bump that renames the install
# without moving them breaks the test pack with an ant "'.../webserverextensions/www/WEB-INF/lib'
# does not exist" immediately after the per-distro build scripts run "Preparing test pack".
#
# They no longer carry the version: each takes --install-dir, or discovers the installed tree, so a
# bump has nothing to stamp here and the rewrite below is a no-op on them. They stay in this list
# for two reasons - a working copy that has not taken that change yet still holds the literal, and a
# literal that comes back here is a regression, which this script reports rather than hides. Treat
# "derived" as the healthy state and "rewritten"/"stale" as a working copy that needs the fix.
$MapGuideInstallPathPaths = @(
    'Bindings\src\Test\Java\build.xml',
    'UnitTest\run_server_tests.sh',
    'UnitTest\run_web_tests.sh',
    'prepare_test_pack.sh'
)

# The version *defaults* that source-tree scripts carry, and so have to follow a bump.
#
# MgDev\cmake_package.sh lays its deb packages out under /usr/local/mapguideopensource-<version> and
# resolves their library dependencies against /usr/local/fdo-<version>, both from variables that
# default to a literal when the caller names neither switch. That default is a carrier: the 4.0.1
# bump left it naming 4.0.0, the packaging then failed its own "is the tree there?" check, and
# because the only callers at the time ignored the exit status the build produced an installer with
# no MapGuide packages in it at all. The Linux build now passes the version and fails its own build
# if the packages carry another one, so a stale default bites only a hand-run - which is exactly the
# run nobody re-checks, so it is restamped here with the rest of the tree.
#
# MgDev\Bindings\setup_linux_native_libs.cmd stages the Linux native libraries out of the common
# tarball into the managed packages' runtimes/linux-x64/native folders, and names the versioned ones
# through SOVER. That default is a carrier: the 4.0.1 bump left it naming 4.0.0, every versioned copy
# missed, and OSGeo.MapGuide.Foundation was packaged without libMgFoundation-*.so - leaving the SWIG
# glue with nothing to bind to on Linux. The script now fails when a library it was told to stage is
# not in the tarball, so drift stops the setup step instead of shipping the package, but the default
# still has to follow a bump or every run of it fails.
#
# Each row names the product whose target version its literal takes, and a regex with one capture
# group around the text that precedes it. A file that no longer matches is reported as "missing"
# rather than skipped: that is the file having been restructured, and the pattern needs bringing
# back in step or the default goes back to drifting unobserved.
$SourceDefaultCarriers = @(
    [pscustomobject]@{
        Path = 'MgDev\cmake_package.sh'
        Rows = @(
            [pscustomobject]@{ Name = 'MG_VER'; Product = 'MapGuide'; Switch = '-MapGuideVersion'; Regex = '(?m)^(MG_VER=)\d+\.\d+\.\d+' }
            [pscustomobject]@{ Name = 'FDO_VER'; Product = 'FDO'; Switch = '-FdoVersion'; Regex = '(?m)^(FDO_VER=)\d+\.\d+\.\d+' }
        )
    }
    [pscustomobject]@{
        Path = 'MgDev\Bindings\setup_linux_native_libs.cmd'
        Rows = @(
            [pscustomobject]@{ Name = 'SOVER'; Product = 'MapGuide'; Switch = '-MapGuideVersion'; Regex = '(?mi)^(\s*set\s+"?SOVER=)\d+\.\d+\.\d+' }
        )
    }
)

# Binary content, skipped by -Scan.
$FdoBinaryPattern = '\.(png|jpe?g|gif|ico|bmp|dll|exe|so|dylib|lib|a|o|obj|zip|gz|bz2|xz|7z|tar|cab|msi|nupkg|jar|class|pdb|PDB|cat|jgw|prj|dbf|shp|shx|cpg|tif|tiff|dt1|dt2|aux|ecw|mdb|bin|chm|pdf|woff2?|ttf|eot|svg)$'

# The files that carry the FDO version, relative to the root of each FDO working copy.
#
# Captured from the commit that bumped FDO's baseline to 4.2 (r7529, "Ticket #926: Update FDO
# Trunk version to 4.2"), which is the authority on what a baseline bump covers, then extended
# with the carriers that were added after it (the CMake build scripts, the odbc provider comment,
# the message resources) and trimmed to the files that exist in both working copies today.
#
# Deliberately absent: Thirdparty/gdal's NEWS, its gifdataset.cpp and its GeoPackage notes, whose
# "4.2.0" is giflib's and spatialite's version, and Thirdparty/openssl's IA-64 assembler, where
# "4,2,0,0" is an ar.pfs register allocation. -Scan skips Thirdparty and what the working copy
# ignores for the same reason, requires the version to stand on its own (so 4.2.15 and 4.2.1.2 do
# not count), and reports the files that mention the old version but are not in this list. Run it
# after adding to the list; a bump does not call it.
$FdoVersionPaths = @(
    'build_linux.sh',
    'build_thirdparty.sh',
    'cmake_bootstrap.sh',
    'cmake_package.sh',
    'createtarzipbinfiles.bat',
    'createtarzipbinfiles2.bat',
    'createtarzipfiles.bat',
    'createtarzipfiles.sh',
    'Fdo\Managed\Project\MgCommon.vcproj',
    'Fdo\Managed\Project\MgCommon.vcxproj',
    'Fdo\Managed\Project\MgFDO.vcproj',
    'Fdo\Managed\Project\MgFDO.vcxproj',
    'Fdo\Managed\Project\MgGeometry.vcproj',
    'Fdo\Managed\Project\MgGeometry.vcxproj',
    'Fdo\Managed\Project\MgSpatial.vcproj',
    'Fdo\Managed\Project\MgSpatial.vcxproj',
    'Fdo\Managed\Src\OSGeo\Common\AssemblyVersion.cpp',
    'Fdo\Managed\Src\OSGeo\Common\MgCommon.rc',
    'Fdo\Managed\Src\OSGeo\FDO\AssemblyVersion.cpp',
    'Fdo\Managed\Src\OSGeo\FDO\mgFDO.rc',
    'Fdo\Managed\Src\OSGeo\Geometry\AssemblyVersion.cpp',
    'Fdo\Managed\Src\OSGeo\Geometry\MgGeometry.rc',
    'Fdo\Managed\Src\OSGeo\Spatial\AssemblyVersion.cpp',
    'Fdo\Managed\Src\OSGeo\Spatial\MgSpatial.rc',
    'Fdo\Python\build_linux.sh',
    'Fdo\Python\FdoWrapper.vcproj',
    'Fdo\Python\Makefile',
    'Fdo\Python\Resource\FdoWrapper.rc',
    'Fdo\Python\UnitTest\providers.xml',
    'Fdo\Python\UnitTest\Src\ClientServicesTest.py',
    'Fdo\Python\UnitTest\UnitTests.sh',
    'Fdo\UnitTest\ClientServicesTest.h',
    'Fdo\Unmanaged\Common.vcproj',
    'Fdo\Unmanaged\Common.vcxproj',
    'Fdo\Unmanaged\Fdo.vcproj',
    'Fdo\Unmanaged\Fdo.vcxproj',
    'Fdo\Unmanaged\Geometry.vcproj',
    'Fdo\Unmanaged\Geometry.vcxproj',
    'Fdo\Unmanaged\Message.vcproj',
    'Fdo\Unmanaged\Message.vcxproj',
    'Fdo\Unmanaged\Spatial.vcproj',
    'Fdo\Unmanaged\Spatial.vcxproj',
    'Fdo\Unmanaged\Src\Common\Common.rc',
    'Fdo\Unmanaged\Src\Fdo\ClientServices\RegistryUtility.cpp',
    'Fdo\Unmanaged\Src\Fdo\Fdo.rc',
    'Fdo\Unmanaged\Src\Geometry\Geometry.rc',
    'Fdo\Unmanaged\Src\Message\MessageStatic.rc',
    'Fdo\Unmanaged\Src\Spatial\Spatial.rc',
    'install\buildall.sh',
    'install\buildfdocore.sh',
    'install\buildfdoprovider.sh',
    'install\dpkgfdocore.sh',
    'install\dpkgfdoprovider.sh',
    'OpenSourceBuild__README.txt',
    'providers.cmake.linux.xml',
    'providers.windows.template.xml',
    'providers.xml',
    'Providers\ArcSDE\build_linux.sh',
    'Providers\ArcSDE\configure',
    'Providers\ArcSDE\configure.in',
    'Providers\ArcSDE\Src\Message\ArcSDEMessage.vcproj',
    'Providers\ArcSDE\Src\Message\ArcSDEMessage.vcxproj',
    'Providers\ArcSDE\Src\Message\ArcSDEMessageStatic.rc',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider.h',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider.rc',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider.vcproj',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider.vcxproj',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider91.rc',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider91.vcproj',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider91.vcxproj',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider92.rc',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider92.vcproj',
    'Providers\ArcSDE\Src\Provider\ArcSDEProvider92.vcxproj',
    'Providers\GDAL\build_linux.sh',
    'Providers\GDAL\config.status',
    'Providers\GDAL\configure',
    'Providers\GDAL\configure.in',
    'Providers\GDAL\Src\FdoRfpGlobals.h',
    'Providers\GDAL\Src\Message\RFPMessage.vcproj',
    'Providers\GDAL\Src\Message\RFPMessage.vcxproj',
    'Providers\GDAL\Src\Overrides\RFPOverrides.rc',
    'Providers\GDAL\Src\Overrides\RFPOverrides.vcproj',
    'Providers\GDAL\Src\Overrides\RFPOverrides.vcxproj',
    'Providers\GDAL\Src\Provider\RFP.vcproj',
    'Providers\GDAL\Src\Provider\RFP.vcxproj',
    'Providers\GDAL\Src\Provider\RFPProvider.rc',
    'Providers\GDAL\Src\UnitTest\providers.xml',
    'Providers\GenericRdbms\build_linux.sh',
    'Providers\GenericRdbms\configure',
    'Providers\GenericRdbms\configure.in',
    'Providers\GenericRdbms\Managed\Project\MgMySqlOverrides.vcproj',
    'Providers\GenericRdbms\Managed\Project\MgMySqlOverrides.vcxproj',
    'Providers\GenericRdbms\Managed\Project\MgOdbcOverrides.vcproj',
    'Providers\GenericRdbms\Managed\Project\MgOdbcOverrides.vcxproj',
    'Providers\GenericRdbms\Managed\Project\MgRdbms.vcproj',
    'Providers\GenericRdbms\Managed\Project\MgRdbms.vcxproj',
    'Providers\GenericRdbms\Managed\Project\MgRdbmsOverrides.vcproj',
    'Providers\GenericRdbms\Managed\Project\MgRdbmsOverrides.vcxproj',
    'Providers\GenericRdbms\Managed\Project\MgSQLServerSpatialOverrides.vcproj',
    'Providers\GenericRdbms\Managed\Project\MgSQLServerSpatialOverrides.vcxproj',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\AssemblyVersion.cpp',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\MgRdbms.rc',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\AssemblyVersion.cpp',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\MgRdbmsOverrides.rc',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\MySQL\AssemblyVersion.cpp',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\MySQL\MgMySqlOverrides.rc',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\ODBC\AssemblyVersion.cpp',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\ODBC\MgOdbcOverrides.rc',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\SQLServerSpatial\AssemblyVersion.cpp',
    'Providers\GenericRdbms\Managed\Src\OSGeo\FDO\Providers\Rdbms\Override\SQLServerSpatial\MgSqlServerOverrides.rc',
    'Providers\GenericRdbms\Nls\fdordbms.vcproj',
    'Providers\GenericRdbms\Nls\fdordbms.vcxproj',
    'Providers\GenericRdbms\Nls\fdordbmsmsgStatic.rc',
    'Providers\GenericRdbms\Src\MySQL\Fdo\FdoRdbmsMySqlProviderInfo.h',
    'Providers\GenericRdbms\Src\MySQL\MySql.rc',
    'Providers\GenericRdbms\Src\MySQL\MySql.vcproj',
    'Providers\GenericRdbms\Src\MySQL\MySql.vcxproj',
    'Providers\GenericRdbms\Src\MySQL\SchemaMgr\MySqlOverrides.rc',
    'Providers\GenericRdbms\Src\MySQL\SchemaMgr\MySqlOverrides.vcproj',
    'Providers\GenericRdbms\Src\MySQL\SchemaMgr\MySqlOverrides.vcxproj',
    'Providers\GenericRdbms\Src\ODBC\Fdo\FdoRdbmsOdbcProviderInfo.h',
    'Providers\GenericRdbms\Src\ODBC\Odbc.cpp',
    'Providers\GenericRdbms\Src\ODBC\Odbc.rc',
    'Providers\GenericRdbms\Src\ODBC\Odbc.vcproj',
    'Providers\GenericRdbms\Src\ODBC\Odbc.vcxproj',
    'Providers\GenericRdbms\Src\ODBC\SchemaMgr\OdbcOverrides.rc',
    'Providers\GenericRdbms\Src\ODBC\SchemaMgr\OdbcOverrides.vcproj',
    'Providers\GenericRdbms\Src\ODBC\SchemaMgr\OdbcOverrides.vcxproj',
    'Providers\GenericRdbms\Src\PostGis\Fdo\FdoRdbmsPostGisProviderInfo.h',
    'Providers\GenericRdbms\Src\PostGis\PostGIS.rc',
    'Providers\GenericRdbms\Src\PostGis\PostGIS.vcproj',
    'Providers\GenericRdbms\Src\PostGis\PostGIS.vcxproj',
    'Providers\GenericRdbms\Src\PostGis\SchemaMgr\PostGISOverrides.rc',
    'Providers\GenericRdbms\Src\PostGis\SchemaMgr\PostGISOverrides.vcproj',
    'Providers\GenericRdbms\Src\PostGis\SchemaMgr\PostGISOverrides.vcxproj',
    'Providers\GenericRdbms\Src\SchemaMgr\RdbmsOverrides.rc',
    'Providers\GenericRdbms\Src\SchemaMgr\RdbmsOverrides.vcproj',
    'Providers\GenericRdbms\Src\SchemaMgr\RdbmsOverrides.vcxproj',
    'Providers\GenericRdbms\Src\SQLServerSpatial\Fdo\FdoRdbmsSqlServerProviderInfo.h',
    'Providers\GenericRdbms\Src\SQLServerSpatial\SchemaMgr\SQLServerSpatialOverrides.rc',
    'Providers\GenericRdbms\Src\SQLServerSpatial\SchemaMgr\SQLServerSpatialOverrides.vcproj',
    'Providers\GenericRdbms\Src\SQLServerSpatial\SchemaMgr\SQLServerSpatialOverrides.vcxproj',
    'Providers\GenericRdbms\Src\SQLServerSpatial\SQLServerSpatial.rc',
    'Providers\GenericRdbms\Src\SQLServerSpatial\SQLServerSpatial.vcproj',
    'Providers\GenericRdbms\Src\SQLServerSpatial\SQLServerSpatial.vcxproj',
    'Providers\GenericRdbms\Src\UnitTest\providers.xml',
    'Providers\GenericRdbms\Src\UnitTest\schemaGenConfig1c_master.txt',
    'Providers\KingOracle\build_linux.sh',
    'Providers\KingOracle\config.status',
    'Providers\KingOracle\configure.in',
    'Providers\KingOracle\src\KgOraUnitTest\providers.xml',
    'Providers\KingOracle\src\Provider\KgOraProvider.h',
    'Providers\OGR\build_linux.sh',
    'Providers\OGR\compile.sh',
    'Providers\OGR\configure',
    'Providers\OGR\configure.in',
    'Providers\OGR\Src\Provider\OgrProvider.h',
    'Providers\OGR\Src\Provider\OGRProvider.rc',
    'Providers\OGR\Src\Provider\OGRProvider.vcproj',
    'Providers\OGR\Src\Provider\OGRProvider.vcxproj',
    'Providers\OGR\Src\UnitTest\providers.xml',
    'Providers\SDF\build_linux.sh',
    'Providers\SDF\configure',
    'Providers\SDF\configure.in',
    'Providers\SDF\Src\Message\SDFMessage.vcproj',
    'Providers\SDF\Src\Message\SDFMessage.vcxproj',
    'Providers\SDF\Src\Message\SDFMessageStatic.rc',
    'Providers\SDF\Src\Provider\SDF.rc',
    'Providers\SDF\Src\Provider\SDF.vcproj',
    'Providers\SDF\Src\Provider\SDF.vcxproj',
    'Providers\SDF\Src\Provider\SDFProvider.h',
    'Providers\SDF\Src\UnitTest\providers.xml',
    'Providers\SHP\build_linux.sh',
    'Providers\SHP\configure',
    'Providers\SHP\configure.in',
    'Providers\SHP\Managed\Project\MgShapeOverrides.vcproj',
    'Providers\SHP\Managed\Project\MgShapeOverrides.vcxproj',
    'Providers\SHP\Managed\Src\OSGeo\FDO\Providers\SHP\Override\AssemblyVersion.cpp',
    'Providers\SHP\Managed\Src\OSGeo\FDO\Providers\SHP\Override\MgShapeOverrides.rc',
    'Providers\SHP\Src\Message\ShpMessage.vcproj',
    'Providers\SHP\Src\Message\ShpMessage.vcxproj',
    'Providers\SHP\Src\Message\ShpMessageStatic.rc',
    'Providers\SHP\Src\Overrides\FdoShpOverrides.rc',
    'Providers\SHP\Src\Overrides\ShpOverrides.vcproj',
    'Providers\SHP\Src\Overrides\ShpOverrides.vcxproj',
    'Providers\SHP\Src\Provider\ShpProvider.h',
    'Providers\SHP\Src\Provider\ShpProvider.rc',
    'Providers\SHP\Src\Provider\ShpProvider.vcproj',
    'Providers\SHP\Src\Provider\ShpProvider.vcxproj',
    'Providers\SHP\Src\UnitTest\providers.xml',
    'Providers\SHP\Src\UnitTest\runTests.sh',
    'Providers\SQLite\build_linux.sh',
    'Providers\SQLite\configure',
    'Providers\SQLite\configure.in',
    'Providers\SQLite\Src\Provider\SQLiteProvider.h',
    'Providers\SQLite\Src\Provider\SQLiteProvider.rc',
    'Providers\SQLite\Src\Provider\SQLiteProvider.vcproj',
    'Providers\SQLite\Src\Provider\SQLiteProvider.vcxproj',
    'Providers\SQLite\Src\UnitTest\providers.xml',
    'Providers\WFS\build_linux.sh',
    'Providers\WFS\configure',
    'Providers\WFS\configure.in',
    'Providers\WFS\Src\Message\WFSMessage.vcproj',
    'Providers\WFS\Src\Message\WFSMessage.vcxproj',
    'Providers\WFS\Src\Message\WFSMessageStatic.rc',
    'Providers\WFS\Src\Provider\FdoWfsProvider.h',
    'Providers\WFS\Src\Provider\FdoWfsProvider.rc',
    'Providers\WFS\Src\Provider\WFSProvider.vcproj',
    'Providers\WFS\Src\Provider\WFSProvider.vcxproj',
    'Providers\WFS\Src\UnitTest\providers.xml',
    'Providers\WMS\build_linux.sh',
    'Providers\WMS\configure',
    'Providers\WMS\configure.in',
    'Providers\WMS\Managed\Project\MgWmsOverrides.vcproj',
    'Providers\WMS\Managed\Project\MgWmsOverrides.vcxproj',
    'Providers\WMS\Managed\Src\OSGeo\FDO\Providers\WMS\Override\AssemblyVersion.cpp',
    'Providers\WMS\Managed\Src\OSGeo\FDO\Providers\WMS\Override\MgWmsOverrides.rc',
    'Providers\WMS\Src\Message\FdoWmsMessageStatic.rc',
    'Providers\WMS\Src\Message\WMSMessage.vcproj',
    'Providers\WMS\Src\Message\WMSMessage.vcxproj',
    'Providers\WMS\Src\Overrides\FdoWmsOverrides.rc',
    'Providers\WMS\Src\Overrides\WMSOverrides.vcproj',
    'Providers\WMS\Src\Overrides\WMSOverrides.vcxproj',
    'Providers\WMS\Src\Provider\FdoWmsGlobals.h',
    'Providers\WMS\Src\Provider\FdoWmsProvider.rc',
    'Providers\WMS\Src\Provider\WMSProvider.vcproj',
    'Providers\WMS\Src\Provider\WMSProvider.vcxproj',
    'Providers\WMS\Src\UnitTest\providers.xml',
    'run_tests.sh',
    'runtestbuild.bat',
    'runtestbuild.sh',
    'setenvironment.sh',
    'Thirdparty\Sqlite3.3.13\configure',
    'Thirdparty\Sqlite3.3.13\configure.in',
    'Thirdparty\util\stampver\readme.txt',
    'Utilities\Common\FDOProviderTemplate\Setup Files\Wizard\Templates\1033\MessageStatic.rc',
    'Utilities\Common\FDOProviderTemplate\Setup Files\Wizard\Templates\1033\Provider.h',
    'Utilities\Common\FDOProviderTemplate\Setup Files\Wizard\Templates\1033\Provider.rc',
    'Utilities\Common\FDOProviderTemplate\Setup Files\Wizard\Templates\1033\providers.xml',
    'Utilities\Common\Managed\Src\OSGeo\FDO\Providers\Common\app.rc',
    'Utilities\Common\Managed\Src\OSGeo\FDO\Providers\Common\AssemblyInfo.cpp',
    'Utilities\ExpressionEngine\ExpressionEngine.vcproj',
    'Utilities\ExpressionEngine\ExpressionEngine.vcxproj',
    'Utilities\ExpressionEngine\Src\ExpressionEngine.rc',
    'Utilities\ODBCDriver\Src\Driver\ODBCDriver.vcproj',
    'Utilities\ODBCDriver\Src\Setup\ODBCSetup.vcproj',
    'Utilities\OWS\FdoOws.rc',
    'Utilities\OWS\OWS.vcproj',
    'Utilities\OWS\OWS.vcxproj',
    'Utilities\SchemaMgr\Nls\SmMessageStatic.rc',
    'Utilities\SchemaMgr\SmMessage.vcproj',
    'Utilities\SchemaMgr\SmMessage.vcxproj'
)

function ConvertTo-FdoLiterals {
    param([string]$Version)
    $p = $Version.Split('.')
    [pscustomobject]@{
        Version = $Version
        Comma   = ($p -join ',')
        Dotted  = ($p -join '.')
        Short   = ($p[0..2] -join '.')
        Padded  = ($p[0..2] -join '.') + '.' + $p[3].PadLeft(4, '0')
    }
}

function Read-TextFile {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        return [pscustomobject]@{ Text = [System.Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3); Encoding = (New-Object System.Text.UTF8Encoding($true)) }
    }
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        return [pscustomobject]@{ Text = [System.Text.Encoding]::Unicode.GetString($bytes, 2, $bytes.Length - 2); Encoding = (New-Object System.Text.UnicodeEncoding($false, $true)) }
    }
    return [pscustomobject]@{ Text = [System.Text.Encoding]::UTF8.GetString($bytes); Encoding = (New-Object System.Text.UTF8Encoding($false)) }
}

function Save-TextFile {
    param([string]$Path, [string]$Text, [System.Text.Encoding]$Encoding)
    [System.IO.File]::WriteAllText($Path, $Text, $Encoding)
}

function Write-Section {
    param([string]$Title)
    Write-Host ''
    Write-Host ("--- $Title " + ('-' * [Math]::Max(3, 78 - $Title.Length))) -ForegroundColor Yellow
}

function Write-Field {
    param([string]$Name, [string]$Value, [ConsoleColor]$Color = [ConsoleColor]::Gray)
    Write-Host ('  {0,-28}: {1}' -f $Name, $Value) -ForegroundColor $Color
}

function Write-Note {
    param([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::DarkGray)
    Write-Host "  $Text" -ForegroundColor $Color
}

function Format-Elapsed {
    param([TimeSpan]$Elapsed)
    if ($Elapsed.TotalMinutes -ge 1) {
        return ('{0}m {1:N0}s' -f [Math]::Floor($Elapsed.TotalMinutes), $Elapsed.Seconds)
    }
    return ('{0:N1}s' -f $Elapsed.TotalSeconds)
}

function Update-FdoTree {
    param(
        [string]$Tree,
        [pscustomobject]$Current,
        [pscustomobject]$Target
    )

    $root = Join-Path $RepoRoot $Tree
    $changed = New-Object System.Collections.ArrayList
    $missing = New-Object System.Collections.ArrayList
    $fromList = 0
    $watch = [Diagnostics.Stopwatch]::StartNew()

    Write-Note ("Checking the {0:N0} known carrier files ..." -f $FdoVersionPaths.Count)
    $apply = $PSCmdlet.ShouldProcess("$Tree ($($FdoVersionPaths.Count) known carrier file(s))", "bump FDO $($Current.Dotted) to $($Target.Dotted)")

    foreach ($rel in $FdoVersionPaths) {
        $path = Join-Path $root $rel
        if (-not (Test-Path -LiteralPath $path)) {
            [void]$missing.Add($rel)
            continue
        }

        $file = Read-TextFile -Path $path
        $text = $file.Text
        $text = $text.Replace($Current.Comma, $Target.Comma)
        $text = $text.Replace($Current.Padded, $Target.Padded)
        $text = $text.Replace($Current.Dotted, $Target.Dotted)
        $text = $text.Replace($Current.Short, $Target.Short)
        if ($text -eq $file.Text) { continue }

        $extension = [System.IO.Path]::GetExtension($rel)
        if (-not $extension) { $extension = [System.IO.Path]::GetFileName($rel) }
        [void]$changed.Add([pscustomobject]@{ Path = $rel; Type = $extension })
        $fromList++

        Write-Verbose "  rewrote $rel"
        if ($apply) {
            Save-TextFile -Path $path -Text $text -Encoding $file.Encoding
        }
    }

    # The CMake build takes its version from these variables rather than from a literal.
    $cmake = Join-Path $RepoRoot "$Tree\CMakeLists.txt"
    if (Test-Path -LiteralPath $cmake) {
        $file = Read-TextFile -Path $cmake
        $text = [regex]::Replace($file.Text, '(?m)^(\s*set\(FDO_VERSION_RELEASE\s+)\d+(\s*\)\s*)$', "`${1}$($Target.Dotted.Split('.')[2])`${2}")
        if ($text -ne $file.Text) {
            [void]$changed.Add([pscustomobject]@{ Path = 'CMakeLists.txt'; Type = 'CMakeLists.txt' })
            Write-Verbose '  rewrote CMakeLists.txt (FDO_VERSION_RELEASE)'
            if ($apply) {
                Save-TextFile -Path $cmake -Text $text -Encoding $file.Encoding
            }
        }
    }

    [pscustomobject]@{
        Tree     = $Tree
        Known    = $FdoVersionPaths.Count
        Changed  = $changed
        FromList = $fromList
        Missing  = $missing
        Elapsed  = $watch.Elapsed
    }
}

function Get-IgnoredPaths {
    # The entries svn itself calls ignored or unversioned, relative to the tree root. A build writes
    # copies of providers.xml, deps.json files, MSBuild caches and mc-generated .rc files into the
    # tree, all of which mention the version without carrying it, so -Scan has to skip them.
    param([string]$Root)

    $set = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($line in @(svn status --no-ignore $Root 2>$null)) {
        if ($line -notmatch '^[I?]') { continue }
        $path = $line.Substring(8).Trim().TrimEnd('\')
        if ($path.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase)) {
            $path = $path.Substring($Root.Length).TrimStart('\')
        }
        [void]$set.Add(($path -replace '/', '\'))
    }
    return , $set
}

function Test-IgnoredPath {
    param([string]$RelativePath, $Ignored)

    if ($Ignored.Contains($RelativePath)) { return $true }
    $prefix = ''
    $parts = $RelativePath.Split('\')
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        $prefix = if ($prefix) { "$prefix\$($parts[$i])" } else { $parts[$i] }
        if ($Ignored.Contains($prefix)) { return $true }
    }
    return $false
}

function Find-UnlistedFdoCarriers {
    # The safety net for the captured list: search the working copy for files that still mention the
    # old version but are not in the list. Reads files only, so no repository access is involved;
    # svn status only asks the working copy what it ignores.
    # Vendored third-party sources are skipped: the 4.2.x numbers in them (openssl RFC sections, gdal,
    # libcurl) are their own, and the boundary guards keep a number like 4.2.15 out of the results.
    param([string]$Tree, [pscustomobject]$Current)

    $root = Join-Path $RepoRoot $Tree
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Write-Note 'Walking the working copy to look for carriers the list does not know ...'
    $ignored = Get-IgnoredPaths -Root $root
    Write-Note ("{0:N0} ignored or unversioned path(s) skipped  ({1})" -f $ignored.Count, (Format-Elapsed $watch.Elapsed))

    $watch.Restart()
    $files = @(Get-ChildItem -LiteralPath $root -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\\.svn\\' -and $_.FullName -notmatch '\\Thirdparty\\' -and $_.FullName -notmatch $FdoBinaryPattern -and $_.Length -lt 2MB })
    Write-Note ("{0:N0} file(s) to search  ({1})" -f $files.Count, (Format-Elapsed $watch.Elapsed))

    $watch.Restart()
    $pattern = '(?<![\d.])' + [regex]::Escape($Current.Dotted) + '(?![\d.])' + '|' +
        '(?<![\d.])' + [regex]::Escape($Current.Comma) + '(?![\d.])' + '|' +
        '(?<![\d.])' + [regex]::Escape($Current.Short) + '(?![\d.])'
    $hits = @(Select-String -LiteralPath $files.FullName -Pattern $pattern -List -ErrorAction SilentlyContinue)
    Write-Note ("{0:N0} file(s) still mention the old version  ({1})" -f $hits.Count, (Format-Elapsed $watch.Elapsed))

    $known = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($p in $FdoVersionPaths) { [void]$known.Add($p) }

    $unlisted = @(foreach ($hit in $hits) {
        $rel = $hit.Path.Substring($root.Length + 1)
        if ($known.Contains($rel)) { continue }
        if (Test-IgnoredPath -RelativePath $rel -Ignored $ignored) { continue }
        [pscustomobject]@{ Path = $rel; Sample = $hit.Line.Trim() }
    })
    return $unlisted
}

function Invoke-MapGuideStamp {
    # The tree's own stampers, run from the MgDev root with the exact version. This deliberately does
    # not go through mapguide_<cfg>_setup.bat: that wrapper adds the SVN revision as the fourth
    # component, which is how a build is prepared but not what a baseline bump means.
    param([pscustomobject]$Target)

    $mgDev = Join-Path $RepoRoot 'MgDev'
    if (-not (Test-Path -LiteralPath $mgDev)) { throw 'MgDev is not present; nothing to stamp.' }
    if (-not $PSCmdlet.ShouldProcess("MgDev ($($Target.Full))", 'stamp MapGuide')) { return }

    foreach ($step in @(
            @{ Name = 'updateversion.vbs'; Command = "cscript //nologo updateversion.vbs /major:$($Target.Major) /minor:$($Target.Minor) /point:$($Target.Point) /build:$($Target.Build)" },
            @{ Name = 'stampassemblies.bat'; Command = "call stampassemblies.bat $($Target.Full)" })) {

        Write-Field 'Running' "MgDev\$($step.Name)"
        $watch = [Diagnostics.Stopwatch]::StartNew()
        Push-Location $mgDev
        try {
            & $env:ComSpec /c $step.Command
            $code = $LASTEXITCODE
            if ($code -ne 0) { throw "$($step.Name) failed with exit code $code" }
        }
        finally {
            Pop-Location
        }
        Write-Field 'Finished' "$($step.Name) in $(Format-Elapsed $watch.Elapsed) (exit $code)" ([ConsoleColor]::Green)
    }
}

function Update-MapGuideWrappers {
    param([pscustomobject]$Current, [pscustomobject]$Target)

    $changed = 0
    foreach ($name in $MapGuideWrappers) {
        $path = Join-Path $RepoRoot $name
        $file = Read-TextFile -Path $path
        $text = $file.Text
        $text = [regex]::Replace($text, '(?m)^(SET MG_VER_MAJOR=)\d+(\s*)$', "`${1}$($Target.Major)`${2}")
        $text = [regex]::Replace($text, '(?m)^(SET MG_VER_MINOR=)\d+(\s*)$', "`${1}$($Target.Minor)`${2}")
        $text = [regex]::Replace($text, '(?m)^(SET MG_VER_BUILD=)\d+(\s*)$', "`${1}$($Target.Point)`${2}")
        if ($text -eq $file.Text) { continue }

        Write-Verbose "  rewrote $name"
        if ($PSCmdlet.ShouldProcess($path, "set MapGuide $($Target.Major).$($Target.Minor).$($Target.Point)")) {
            Save-TextFile -Path $path -Text $text -Encoding $file.Encoding
        }
        $changed++
    }
    return $changed
}

function Get-MapGuideInstallPaths {
    # The /usr/local/mapguideopensource-<version> spellings the text still holds. None means the file
    # derives the install tree (--install-dir or discovery), which is the state a bump should find.
    param([string]$Text)
    return @([regex]::Matches($Text, '(?<=/usr/local/mapguideopensource-)\d+\.\d+\.\d+') |
        ForEach-Object { $_.Value } | Select-Object -Unique)
}

function Update-MapGuideInstallPaths {
    # Rewrites the pinned install tree in the known MgDev carriers to the target version. A file that
    # derives the path has nothing to rewrite and is reported as such; that is not a failure, it is
    # the post-fix state. Only writes when a MapGuide version was requested, so an FDO-only bump
    # reports drift instead of silently editing MgDev.
    param([pscustomobject]$Target, [bool]$Apply)

    $results = New-Object System.Collections.ArrayList
    $mgDev = Join-Path $RepoRoot 'MgDev'
    foreach ($rel in $MapGuideInstallPathPaths) {
        $path = Join-Path $mgDev $rel
        if (-not (Test-Path -LiteralPath $path)) {
            [void]$results.Add([pscustomobject]@{ Path = $rel; State = 'absent'; From = @(); To = @() })
            continue
        }

        $file = Read-TextFile -Path $path
        $found = @(Get-MapGuideInstallPaths -Text $file.Text)
        if ($found.Count -eq 0) {
            [void]$results.Add([pscustomobject]@{ Path = $rel; State = 'derived'; From = @(); To = @() })
            continue
        }

        $text = [regex]::Replace($file.Text, '(?<=/usr/local/mapguideopensource-)\d+\.\d+\.\d+', $Target.Base)
        if ($text -eq $file.Text) {
            [void]$results.Add([pscustomobject]@{ Path = $rel; State = 'current'; From = $found; To = @($Target.Base) })
            continue
        }
        if (-not $Apply) {
            [void]$results.Add([pscustomobject]@{ Path = $rel; State = 'stale'; From = $found; To = @($Target.Base) })
            continue
        }
        $written = $PSCmdlet.ShouldProcess($path, "set the MapGuide install tree to $($Target.Base)")
        if ($written) {
            Save-TextFile -Path $path -Text $text -Encoding $file.Encoding
        }
        [void]$results.Add([pscustomobject]@{ Path = $rel; State = $(if ($written) { 'rewritten' } else { 'planned' }); From = $found; To = @($Target.Base) })
    }
    return $results
}

function Get-SourceDefaultLiteral {
    # The three-component spelling a default is written with: the MapGuide install prefix and the FDO
    # library directory both take major.minor.point, never the fourth component. $null means this run
    # has no target for that product, so its default cannot be judged - not that it is correct.
    param($Target, [string]$Product)
    if (-not $Target) { return $null }
    if ($Product -eq 'FDO') { return $Target.Short }
    return $Target.Base
}

function Update-SourceDefaults {
    # Restamps the version defaults in $SourceDefaultCarriers to the versions this run targets. Only a
    # product whose version was requested is rewritten, so -FdoVersion alone reports the MapGuide
    # default as stale instead of silently editing MgDev. The file is written once, and only when
    # every row that needed it could be rewritten.
    param(
        [pscustomobject]$MapGuideTarget,
        [pscustomobject]$FdoTarget,
        [bool]$ApplyMapGuide,
        [bool]$ApplyFdo
    )

    $results = New-Object System.Collections.ArrayList
    foreach ($carrier in $SourceDefaultCarriers) {
        $path = Join-Path $RepoRoot $carrier.Path
        if (-not (Test-Path -LiteralPath $path)) {
            [void]$results.Add([pscustomobject]@{ Path = $carrier.Path; Name = '(file)'; Product = ''; Switch = ''; State = 'absent'; From = $null; To = $null })
            continue
        }

        $file = Read-TextFile -Path $path
        $text = $file.Text
        $pending = New-Object System.Collections.ArrayList
        foreach ($row in $carrier.Rows) {
            $apply = if ($row.Product -eq 'FDO') { $ApplyFdo } else { $ApplyMapGuide }
            $target = if ($row.Product -eq 'FDO') { $FdoTarget } else { $MapGuideTarget }
            $to = Get-SourceDefaultLiteral -Target $target -Product $row.Product

            $match = [regex]::Match($text, $row.Regex)
            if (-not $match.Success) {
                [void]$results.Add([pscustomobject]@{ Path = $carrier.Path; Name = $row.Name; Product = $row.Product; Switch = $row.Switch; State = 'missing'; From = $null; To = $to })
                continue
            }
            $from = [regex]::Match($match.Value, '\d+\.\d+\.\d+').Value
            if (-not $to) {
                [void]$results.Add([pscustomobject]@{ Path = $carrier.Path; Name = $row.Name; Product = $row.Product; Switch = $row.Switch; State = 'unknown'; From = $from; To = $null })
                continue
            }
            if ($from -eq $to) {
                [void]$results.Add([pscustomobject]@{ Path = $carrier.Path; Name = $row.Name; Product = $row.Product; Switch = $row.Switch; State = 'current'; From = $from; To = $to })
                continue
            }
            if (-not $apply) {
                [void]$results.Add([pscustomobject]@{ Path = $carrier.Path; Name = $row.Name; Product = $row.Product; Switch = $row.Switch; State = 'stale'; From = $from; To = $to })
                continue
            }

            $text = [regex]::Replace($text, $row.Regex, "`${1}$to")
            $result = [pscustomobject]@{ Path = $carrier.Path; Name = $row.Name; Product = $row.Product; Switch = $row.Switch; State = 'rewritten'; From = $from; To = $to }
            [void]$pending.Add($result)
            [void]$results.Add($result)
        }

        if ($pending.Count -gt 0) {
            $written = $PSCmdlet.ShouldProcess($path, "set the version defaults to this bump")
            if ($written) { Save-TextFile -Path $path -Text $text -Encoding $file.Encoding }
            foreach ($result in $pending) {
                if (-not $written) { $result.State = 'planned' }
                Write-Verbose "  $($result.State) $($carrier.Path) $($result.Name): $($result.From) -> $($result.To)"
            }
        }
    }
    return $results
}

function Update-InstallerFdoVersion {
    param([pscustomobject]$Current, [pscustomobject]$Target)

    $file = Read-TextFile -Path $InstallerWxs
    $text = [regex]::Replace($file.Text, '(<Property Id="FDO_VERSION"[^>]*Value=")[^"]*(")', "`${1}$($Target.Dotted)`${2}")
    if ($text -eq $file.Text) { return $false }

    if ($PSCmdlet.ShouldProcess($InstallerWxs, "set FDO_VERSION to $($Target.Dotted)")) {
        Save-TextFile -Path $InstallerWxs -Text $text -Encoding $file.Encoding
    }
    return $true
}

function Get-CurrentMapGuideVersion {
    $file = Read-TextFile -Path (Join-Path $RepoRoot 'mapguide_rel.bat')
    $major = [regex]::Match($file.Text, '(?m)^SET MG_VER_MAJOR=(\d+)').Groups[1].Value
    $minor = [regex]::Match($file.Text, '(?m)^SET MG_VER_MINOR=(\d+)').Groups[1].Value
    $point = [regex]::Match($file.Text, '(?m)^SET MG_VER_BUILD=(\d+)').Groups[1].Value
    if (-not ($major -and $minor -and $point)) {
        throw 'Could not read MG_VER_MAJOR/MG_VER_MINOR/MG_VER_BUILD from mapguide_rel.bat'
    }

    # What the tree actually carries now: updateversion.vbs stamps this header, and every .rc file
    # with it, so it says whether the setup script still has work to do even when the wrappers have
    # already been edited.
    $stamped = $null
    $header = Join-Path $RepoRoot 'MgDev\Common\ProductVersion.h'
    if (Test-Path -LiteralPath $header) {
        $match = [regex]::Match((Read-TextFile -Path $header).Text, 'const STRING ProductVersion = L"([^"]*)"')
        if ($match.Success) { $stamped = $match.Groups[1].Value }
    }

    [pscustomobject]@{ Major = $major; Minor = $minor; Point = $point; Base = "$major.$minor.$point"; Stamped = $stamped }
}

function Get-CurrentFdoVersion {
    param([string]$Tree)
    $registry = Join-Path $RepoRoot "$Tree\providers.xml"
    if (-not (Test-Path -LiteralPath $registry)) { return $null }
    $match = [regex]::Match((Read-TextFile -Path $registry).Text, '<FeatureDataObjectsVersion>([0-9.]+)</FeatureDataObjectsVersion>')
    if (-not $match.Success) { return $null }
    return $match.Groups[1].Value
}

# ---------------------------------------------------------------------------
# Validate the request against what the trees currently carry.
# ---------------------------------------------------------------------------

$totalWatch = [Diagnostics.Stopwatch]::StartNew()

Write-Section 'Bump-Version'
Write-Field 'Repository' $RepoRoot
Write-Field 'MapGuide requested' $(if ($MapGuideVersion) { $MapGuideVersion } else { 'not supplied - unchanged' })
Write-Field 'FDO requested' $(if ($FdoVersion) { $FdoVersion } else { 'not supplied - unchanged' })
Write-Field 'FDO trees' ($FdoTrees -join ', ')
Write-Field 'FDO carrier files' ("$($FdoVersionPaths.Count) per tree (captured list)")
Write-Field 'MapGuide stamp' $(if ($SkipMapGuideStamp) { 'skipped (-SkipMapGuideStamp)' } else { 'MgDev\updateversion.vbs + MgDev\stampassemblies.bat' })
Write-Field 'MapGuide install paths' ("$($MapGuideInstallPathPaths.Count) MgDev file(s) checked for a pinned /usr/local/mapguideopensource tree")
Write-Field 'Source-tree defaults' ("$(@($SourceDefaultCarriers | ForEach-Object { $_.Rows }).Count) version default(s) in $($SourceDefaultCarriers.Count) script(s)")
Write-Field 'Deep scan' $(if ($Scan) { 'yes (-Scan)' } else { 'no (-Scan to verify the list)' })
Write-Field 'Installer' $InstallerWxs
if ($WhatIfPreference) {
    Write-Field 'Mode' 'WhatIf - nothing will be written' ([ConsoleColor]::Cyan)
}

if (-not ($MapGuideVersion -or $FdoVersion -or $Scan)) {
    throw 'Nothing to do: pass -MapGuideVersion, -FdoVersion or both (or -Scan to check the carrier list).'
}

Write-Section 'Current versions'
$currentMapGuide = Get-CurrentMapGuideVersion
$targetMapGuide = if ($MapGuideVersion) {
    $p = $MapGuideVersion.Split('.')
    [pscustomobject]@{ Major = $p[0]; Minor = $p[1]; Point = $p[2]; Build = $p[3]; Base = "$($p[0]).$($p[1]).$($p[2])"; Full = $MapGuideVersion }
}
else {
    $currentMapGuide
}
Write-Field 'MapGuide wrappers' $currentMapGuide.Base
foreach ($wrapper in $MapGuideWrappers) {
    Write-Note $wrapper
}
Write-Field 'MapGuide tree' $(if ($currentMapGuide.Stamped) { "$($currentMapGuide.Stamped) (MgDev\Common\ProductVersion.h)" } else { '(ProductVersion.h not found)' })

$currentFdoVersions = [ordered]@{}
foreach ($tree in $FdoTrees) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $tree))) {
        Write-Warning "$tree is not present; skipping it."
        continue
    }
    $currentFdoVersions[$tree] = Get-CurrentFdoVersion -Tree $tree
    $found = if ($currentFdoVersions[$tree]) { $currentFdoVersions[$tree] } else { '(not found in providers.xml)' }
    Write-Field "FDO $tree" $found
}

if (($FdoVersion -or $Scan) -and $currentFdoVersions.Count -eq 0) { throw 'Neither FDO working copy is present.' }
$distinctFdo = @($currentFdoVersions.Values | Where-Object { $_ } | Select-Object -Unique)
if ($distinctFdo.Count -gt 1) {
    $detail = ($currentFdoVersions.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '
    if ($FdoVersion -or $Scan) {
        throw "The FDO working copies disagree about the current version: $detail. Bring them in step first."
    }
    Write-Warning "The FDO working copies disagree about the current version: $detail. This run leaves FDO alone, so it continues."
}
$currentFdo = if ($distinctFdo.Count -ge 1) { ConvertTo-FdoLiterals -Version $distinctFdo[0] } else { $null }
$targetFdo = if ($FdoVersion) { ConvertTo-FdoLiterals -Version $FdoVersion } else { $currentFdo }
$fdoMoves = [bool]($currentFdo -and $targetFdo -and $currentFdo.Dotted -ne $targetFdo.Dotted)

$wrapperMoves = [bool]($MapGuideVersion -and $currentMapGuide.Base -ne $targetMapGuide.Base)
# The wrappers only carry three components, so a tree stamped 4.0.1.<revision> is already "at" 4.0.1
# as far as they are concerned; compare the exact version to decide whether the stampers must run.
$treeMoves = [bool]($MapGuideVersion -and $currentMapGuide.Stamped -and $currentMapGuide.Stamped -ne $targetMapGuide.Full)
$mapGuideMoves = $wrapperMoves -or $treeMoves

Write-Section 'Plan'
if ($mapGuideMoves) {
    Write-Field 'MapGuide constants' $(if ($wrapperMoves) { "$($currentMapGuide.Base) -> $($targetMapGuide.Base)" } else { "$($currentMapGuide.Base) (already set)" }) ([ConsoleColor]::Cyan)
    Write-Field 'MapGuide tree' "$(if ($currentMapGuide.Stamped) { $currentMapGuide.Stamped } else { '(unknown)' }) -> $($targetMapGuide.Full)  (updateversion.vbs, stampassemblies.bat)" ([ConsoleColor]::Cyan)
}
else {
    Write-Field 'MapGuide' "$($currentMapGuide.Base) (unchanged; the tree carries $($currentMapGuide.Stamped))"
}
if ($fdoMoves) {
    Write-Field 'FDO' "$($currentFdo.Dotted) -> $($targetFdo.Dotted)  (provider names stay $($targetFdo.Version.Split('.')[0]).$($targetFdo.Version.Split('.')[1]))" ([ConsoleColor]::Cyan)
    Write-Note "FDO rewrites four-component $($targetFdo.Dotted), $($targetFdo.Comma) and $($targetFdo.Padded), plus three-component $($targetFdo.Short), in the captured carrier list."
    Write-Note 'Per-file detail is available with -Verbose.'
}
else {
    Write-Field 'FDO' "$(if ($currentFdo) { $currentFdo.Dotted } else { '(unknown)' }) (unchanged)"
}

# ---------------------------------------------------------------------------
# FDO: stamp the captured carrier list in both working copies.
# ---------------------------------------------------------------------------

$fdoResults = @()
if ($fdoMoves) {
    foreach ($tree in @($currentFdoVersions.Keys)) {
        Write-Section "FDO: $tree"
        $result = Update-FdoTree -Tree $tree -Current $currentFdo -Target $targetFdo
        $fdoResults += $result

        Write-Field 'Known carrier files' $result.Known
        Write-Field 'Carrier files rewritten' $result.FromList ([ConsoleColor]::Green)
        if ($result.Changed.Count -gt $result.FromList) { Write-Field 'CMakeLists.txt' 'rewritten (FDO_VERSION_RELEASE)' }
        Write-Field 'Listed but absent' $result.Missing.Count
        Write-Field 'Elapsed' (Format-Elapsed $result.Elapsed)

        if ($result.Missing.Count -gt 0) {
            Write-Note 'These entries of the list do not exist in this tree (skipped):'
            $result.Missing | Select-Object -First 10 | ForEach-Object { Write-Note "  $_" }
        }
        if ($result.Changed.Count -gt 0) {
            Write-Note 'By file type:'
            $result.Changed | Group-Object Type | Sort-Object Count -Descending | ForEach-Object {
                Write-Note ('  {0,-16} {1,4}' -f $_.Name, $_.Count)
            }
        }
    }
}
else {
    Write-Section 'FDO'
    if ($FdoVersion) {
        Write-Field 'Action' 'already at the requested version; nothing to stamp'
    }
    else {
        Write-Field 'Action' 'not requested; FDO and the installer keep the version they carry'
    }
}

if ($Scan) {
    $unlisted = @()
    foreach ($tree in $FdoTrees) {
        if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $tree))) { continue }
        Write-Section "Deep scan: $tree"
        if (-not $currentFdo) {
            Write-Field 'Action' 'skipped; the version the trees carry could not be read from providers.xml'
            continue
        }
        $found = @(Find-UnlistedFdoCarriers -Tree $tree -Current $currentFdo)
        Write-Field 'Carriers outside the list' $found.Count $(if ($found.Count -gt 0) { [ConsoleColor]::Yellow } else { [ConsoleColor]::Green })
        $unlisted += $found
    }
    if ($unlisted.Count -gt 0) {
        Write-Note 'Confirm each of these is not the FDO version, then add the ones that are to $FdoVersionPaths:'
        $unlisted | Group-Object Path | ForEach-Object {
            Write-Note ("  {0}" -f $_.Name) ([ConsoleColor]::Yellow)
            Write-Note ("    {0}" -f $_.Group[0].Sample)
        }
    }
}

# ---------------------------------------------------------------------------
# Installer and MapGuide constants.
# ---------------------------------------------------------------------------

Write-Section 'Installer and MapGuide version constants'

$installerText = Read-TextFile -Path $InstallerWxs
$installerVersion = [regex]::Match($installerText.Text, '<Property Id="FDO_VERSION"[^>]*Value="([^"]*)"').Groups[1].Value
if ($fdoMoves -and (Update-InstallerFdoVersion -Current $currentFdo -Target $targetFdo)) {
    Write-Field 'Installer FDO_VERSION' "$installerVersion -> $($targetFdo.Dotted)" ([ConsoleColor]::Green)
}
else {
    Write-Field 'Installer FDO_VERSION' "$installerVersion (unchanged)"
}
$small = [regex]::Match($installerText.Text, '<Property Id="FDO_VERSION_SMALL"[^>]*Value="([^"]*)"').Groups[1].Value
Write-Note "FDO_VERSION_SMALL stays $small - it forms the OSGeo.<provider>.$small names FdoRegUtil registers."

if ($wrapperMoves) {
    $changed = Update-MapGuideWrappers -Current $currentMapGuide -Target $targetMapGuide
    Write-Field 'MapGuide wrappers' "$($currentMapGuide.Base) -> $($targetMapGuide.Base) in $changed file(s)" ([ConsoleColor]::Green)
    $MapGuideWrappers | ForEach-Object { Write-Note "  $_" }
}
else {
    Write-Field 'MapGuide wrappers' "$($currentMapGuide.Base) (unchanged)"
}

# The MgDev files that name the install tree. A file that derives the path is the healthy state;
# one that still pins an older tree is rewritten when a MapGuide version was requested, and merely
# reported otherwise (so -FdoVersion alone shows the drift without touching MgDev).
$installPathResults = @(Update-MapGuideInstallPaths -Target $targetMapGuide -Apply ([bool]$MapGuideVersion))
$rewritten = @($installPathResults | Where-Object { $_.State -eq 'rewritten' })
$planned = @($installPathResults | Where-Object { $_.State -eq 'planned' })
$derived = @($installPathResults | Where-Object { $_.State -eq 'derived' })
$stale = @($installPathResults | Where-Object { $_.State -eq 'stale' })
$upToDate = @($installPathResults | Where-Object { $_.State -eq 'current' })
$absent = @($installPathResults | Where-Object { $_.State -eq 'absent' })
$installPathColor = if ($stale.Count -gt 0) { [ConsoleColor]::Yellow } elseif ($rewritten.Count -gt 0) { [ConsoleColor]::Green } elseif ($planned.Count -gt 0) { [ConsoleColor]::Cyan } else { [ConsoleColor]::Gray }
$installPathDetail = "{0} of {1} file(s) derive the tree; {2} pin {3}; {4} rewritten; {5} stale; {6} absent" -f `
    $derived.Count, $MapGuideInstallPathPaths.Count, $upToDate.Count, $targetMapGuide.Base, $rewritten.Count, $stale.Count, $absent.Count
if ($planned.Count -gt 0) { $installPathDetail += "; $($planned.Count) would be rewritten" }
Write-Field 'MapGuide install paths' $installPathDetail $installPathColor
foreach ($result in @($rewritten) + @($planned) + @($upToDate) + @($stale)) {
    $from = ($result.From | Select-Object -Unique) -join ', '
    switch ($result.State) {
        'rewritten' { Write-Note ("  {0}  {1} -> {2}" -f $result.Path, $from, $result.To[0]) ([ConsoleColor]::Green) }
        'planned' { Write-Note ("  {0}  {1} -> {2} (not written: -WhatIf)" -f $result.Path, $from, $result.To[0]) ([ConsoleColor]::Cyan) }
        'current' { Write-Note ("  {0}  {1} (already the target)" -f $result.Path, $from) }
        'stale' { Write-Note ("  {0}  {1} -> {2} (not rewritten: no -MapGuideVersion)" -f $result.Path, $from, $result.To[0]) ([ConsoleColor]::Yellow) }
    }
}
if ($stale.Count -gt 0) {
    Write-Note 'A MapGuide install path is pinned to a version this bump does not target. Pass -MapGuideVersion,' ([ConsoleColor]::Yellow)
    Write-Note 'or run the version those files name, before building the test pack.' ([ConsoleColor]::Yellow)
}

# The version defaults that source-tree scripts fall back to, restamped with the same rule as the
# install paths: a product whose version was requested is rewritten, the other is reported as stale.
$sourceDefaultResults = @(Update-SourceDefaults -MapGuideTarget $targetMapGuide -FdoTarget $targetFdo `
        -ApplyMapGuide ([bool]$MapGuideVersion) -ApplyFdo ([bool]$FdoVersion))
$defaultsRewritten = @($sourceDefaultResults | Where-Object { $_.State -eq 'rewritten' })
$defaultsPlanned = @($sourceDefaultResults | Where-Object { $_.State -eq 'planned' })
$defaultsStale = @($sourceDefaultResults | Where-Object { $_.State -eq 'stale' })
$defaultsUnchanged = @($sourceDefaultResults | Where-Object { $_.State -eq 'current' })
$defaultsUnjudged = @($sourceDefaultResults | Where-Object { $_.State -eq 'unknown' })
# A file that is not in this working copy is not a problem - the working copy may predate it - but a
# literal the pattern no longer finds is: the script has stopped seeing a default that a hand-run
# still uses, which is the failure this list exists to prevent.
$defaultsNotFound = @($sourceDefaultResults | Where-Object { $_.State -eq 'missing' -or $_.State -eq 'absent' })
$defaultsUnseen = @($sourceDefaultResults | Where-Object { $_.State -eq 'missing' })
$defaultsColor = if ($defaultsUnseen.Count -gt 0) { [ConsoleColor]::Yellow } elseif ($defaultsStale.Count -gt 0) { [ConsoleColor]::Yellow } elseif ($defaultsRewritten.Count -gt 0) { [ConsoleColor]::Green } elseif ($defaultsPlanned.Count -gt 0) { [ConsoleColor]::Cyan } else { [ConsoleColor]::Gray }
$defaultsDetail = "{0} default(s); {1} rewritten; {2} already the target; {3} stale; {4} not found; {5} no target this run" -f `
    $sourceDefaultResults.Count, $defaultsRewritten.Count, $defaultsUnchanged.Count, $defaultsStale.Count, $defaultsNotFound.Count, $defaultsUnjudged.Count
if ($defaultsPlanned.Count -gt 0) { $defaultsDetail += "; $($defaultsPlanned.Count) would be rewritten" }
Write-Field 'Source-tree defaults' $defaultsDetail $defaultsColor
foreach ($result in @($defaultsRewritten) + @($defaultsPlanned) + @($defaultsStale) + @($defaultsUnchanged) + @($defaultsUnjudged) + @($defaultsNotFound)) {
    $product = $result.Product
    switch ($result.State) {
        'rewritten' { Write-Note ("  {0}  {1} {2} -> {3}" -f $result.Path, $result.Name, $result.From, $result.To) ([ConsoleColor]::Green) }
        'planned' { Write-Note ("  {0}  {1} {2} -> {3} (not written: -WhatIf)" -f $result.Path, $result.Name, $result.From, $result.To) ([ConsoleColor]::Cyan) }
        'current' { Write-Note ("  {0}  {1} {2} (already the target)" -f $result.Path, $result.Name, $result.From) }
        'stale' { Write-Note ("  {0}  {1} {2} -> {3} (not rewritten: no {4})" -f $result.Path, $result.Name, $result.From, $result.To, $result.Switch) ([ConsoleColor]::Yellow) }
        'unknown' { Write-Note ("  {0}  {1} {2} (no {3} version to compare against)" -f $result.Path, $result.Name, $result.From, $product) }
        'missing' { Write-Note ("  {0}  no {1} default found - the file no longer looks like the pattern" -f $result.Path, $result.Name) ([ConsoleColor]::Yellow) }
        'absent' { Write-Note ("  {0}  not present in this working copy" -f $result.Path) }
    }
}
if ($defaultsUnseen.Count -gt 0) {
    Write-Note 'A source-tree default could not be found. Check the pattern in $SourceDefaultCarriers against' ([ConsoleColor]::Yellow)
    Write-Note 'the file: a default this script cannot see is one a hand-run will use, at the wrong version.' ([ConsoleColor]::Yellow)
}

# ---------------------------------------------------------------------------
# MapGuide: stamp MgDev with the exact version, through its own two scripts.
# ---------------------------------------------------------------------------

Write-Section 'MapGuide stamping'
if (-not $mapGuideMoves) {
    Write-Field 'Action' "nothing to stamp; the tree already carries $($currentMapGuide.Stamped)"
    Write-Note 'Run mapguide_<cfg>_setup.bat after rebuilding FDO to restage it into MgDev\Oem\FDO.'
}
elseif ($SkipMapGuideStamp -or $WhatIfPreference) {
    Write-Field 'Action' 'skipped; run the stampers by hand if you want them'
    Write-Note "The tree keeps $($currentMapGuide.Stamped)."
}
else {
    Invoke-MapGuideStamp -Target $targetMapGuide

    $productVersion = Join-Path $RepoRoot 'MgDev\Common\ProductVersion.h'
    if (Test-Path -LiteralPath $productVersion) {
        $stamped = [regex]::Match((Read-TextFile -Path $productVersion).Text, 'const STRING ProductVersion = L"([^"]*)"').Groups[1].Value
        $color = if ($stamped -eq $targetMapGuide.Full) { [ConsoleColor]::Green } else { [ConsoleColor]::Yellow }
        Write-Field 'Stamped ProductVersion' $stamped $color
    }
}

# ---------------------------------------------------------------------------
# What changed, and what to do next.
# ---------------------------------------------------------------------------

Write-Section 'Summary'
if ($fdoMoves) {
    foreach ($result in $fdoResults) {
        Write-Field "FDO $($result.Tree)" ("{0} of {1} carrier file(s) rewritten" -f $result.FromList, $result.Known) ([ConsoleColor]::Green)
    }
    Write-Field 'FDO version' "$($currentFdo.Dotted) -> $($targetFdo.Dotted)"
    Write-Field 'FDO provider names' "$($targetFdo.Version.Split('.')[0]).$($targetFdo.Version.Split('.')[1]) (unchanged)"
    Write-Field 'Installer FDO_VERSION' $targetFdo.Dotted
}
else {
    Write-Field 'FDO version' "$(if ($currentFdo) { $currentFdo.Dotted } else { '(unknown)' }) (unchanged)"
}
Write-Field 'MapGuide version' $(if ($mapGuideMoves) { "$($currentMapGuide.Stamped) -> $($targetMapGuide.Full)" } else { "$($currentMapGuide.Base) (unchanged)" })
Write-Field 'MapGuide install paths' $(if ($rewritten.Count -gt 0) { "$($rewritten.Count) MgDev file(s) rewritten to $($targetMapGuide.Base)" } elseif ($planned.Count -gt 0) { "$($planned.Count) MgDev file(s) would be rewritten to $($targetMapGuide.Base)" } elseif ($stale.Count -gt 0) { "$($stale.Count) MgDev file(s) pinned to another version (not rewritten)" } else { "$($derived.Count) derive the tree, $($upToDate.Count) pin $($targetMapGuide.Base); nothing to rewrite" }) $(if ($stale.Count -gt 0) { [ConsoleColor]::Yellow } elseif ($rewritten.Count -gt 0) { [ConsoleColor]::Green } elseif ($planned.Count -gt 0) { [ConsoleColor]::Cyan } else { [ConsoleColor]::Gray })
Write-Field 'Source-tree defaults' $(if ($defaultsUnseen.Count -gt 0) { "$($defaultsUnseen.Count) not found - the pattern needs updating" } elseif ($defaultsStale.Count -gt 0) { "$($defaultsStale.Count) name another version (not rewritten)" } elseif ($defaultsRewritten.Count -gt 0) { "$($defaultsRewritten.Count) restamped to this bump" } elseif ($defaultsPlanned.Count -gt 0) { "$($defaultsPlanned.Count) would be restamped" } else { "$($defaultsUnchanged.Count) already the target; nothing to rewrite" }) $defaultsColor
Write-Field 'Total elapsed' (Format-Elapsed $totalWatch.Elapsed)

if ($fdoMoves -or $mapGuideMoves) {
    Write-Host ''
    Write-Host '  Nothing has been rebuilt. Next steps:' -ForegroundColor Yellow
    if ($fdoMoves) {
        Write-Note 'fdo_rel.bat                 rebuild FDO so the binaries carry the new version'
        Write-Note 'fdo_dbg.bat                 the same for the Debug tree, if you build Debug'
        Write-Note 'mapguide_rel_setup.bat      restage the rebuilt FDO into MgDev\Oem\FDO'
    }
    elseif ($mapGuideMoves) {
        Write-Note 'mapguide_rel_setup.bat      before a build: restages FDO and restamps the tree with the SVN revision'
    }
    Write-Note 'mapguide_rel.bat            rebuild MapGuide (BUILD_INSTALLER=1 for the MSI)'
}
