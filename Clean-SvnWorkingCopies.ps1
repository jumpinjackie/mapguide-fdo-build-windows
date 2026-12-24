<#
.SYNOPSIS
    Remove unversioned items and revert local changes in the build working copies.

.DESCRIPTION
    Cleans fdo-dbg, fdo-rel, and MgDev. Ignored items are not removed.
    Use -WhatIf to review the operations before running them.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param()

$ErrorActionPreference = 'Stop'

$expectedWorkingCopies = @('fdo-dbg', 'fdo-rel', 'MgDev') | ForEach-Object {
    Join-Path -Path $PSScriptRoot -ChildPath $_
}

$workingCopies = @(
    foreach ($workingCopy in $expectedWorkingCopies) {
        if (Test-Path -LiteralPath $workingCopy -PathType Container) {
            $workingCopy
        }
        else {
            Write-Verbose "Skipping missing working-copy directory: $workingCopy"
        }
    }
)

if ($workingCopies.Count -eq 0) {
    return
}

$svn = Get-Command svn -CommandType Application -ErrorAction Stop

foreach ($workingCopy in $workingCopies) {
    $reportedRoot = & $svn.Source info --show-item wc-root $workingCopy
    if ($LASTEXITCODE -ne 0) {
        throw "Could not read the SVN working-copy root: $workingCopy"
    }

    $expectedRoot = [System.IO.Path]::GetFullPath($workingCopy).TrimEnd('\')
    $reportedRoot = [System.IO.Path]::GetFullPath("$reportedRoot".Trim()).TrimEnd('\')
    if (-not [string]::Equals(
        $reportedRoot,
        $expectedRoot,
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
        throw "Expected an SVN working-copy root at '$workingCopy', but SVN reported '$reportedRoot'."
    }
}

foreach ($workingCopy in $workingCopies) {
    if ($PSCmdlet.ShouldProcess(
        $workingCopy,
        'Remove unversioned items and revert all local changes'
    )) {
        & $svn.Source cleanup --remove-unversioned $workingCopy
        if ($LASTEXITCODE -ne 0) {
            throw "SVN cleanup failed for '$workingCopy' (exit code $LASTEXITCODE)."
        }

        & $svn.Source revert --recursive --remove-added $workingCopy
        if ($LASTEXITCODE -ne 0) {
            throw "SVN revert failed for '$workingCopy' (exit code $LASTEXITCODE)."
        }
    }
}
