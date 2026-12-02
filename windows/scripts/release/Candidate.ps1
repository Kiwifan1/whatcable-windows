Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/Signing.ps1"

function Assert-CandidateVersion {
    param([string] $Version)
    if ($Version -cnotmatch '\A(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\.(0|[1-9][0-9]{0,4})\z' -or
        @($Version.Split('.') | Where-Object { [int]$_ -gt 65535 }).Count) {
        throw 'Use canonical major.minor.patch with each component between 0 and 65535.'
    }
}

function New-CandidateIdentity {
    param(
        [Parameter(Mandatory)][string] $Version, [Parameter(Mandatory)][string] $SourceSha,
        [Parameter(Mandatory)][string] $Repository, [Parameter(Mandatory)][string] $SourceRef,
        [Parameter(Mandatory)][bool] $RefProtected, [Parameter(Mandatory)][string] $RunId,
        [Parameter(Mandatory)][string] $RunAttempt
    )
    Assert-CandidateVersion $Version
    if ($SourceSha -cnotmatch '\A[0-9a-f]{40}\z') { throw 'Expected a full lowercase source commit SHA.' }
    foreach ($id in @($RunId, $RunAttempt)) {
        if ($id -cnotmatch '\A[1-9][0-9]{0,18}\z') { throw 'Invalid run ID or attempt.' }
    }
    # upload-artifact assigns the numeric ID *after* these bytes are sealed.
    # The attempt-specific name is inside; the ID and archive digest are bound outside.
    return [ordered]@{
        schema = 'whatcable.windows-candidate.v1'
        repository = $Repository; workflow = '.github/workflows/windows-release.yml'
        sourceRef = $SourceRef; refProtected = $RefProtected; sourceSha = $SourceSha
        version = $Version; runId = $RunId; runAttempt = $RunAttempt
        artifactName = "windows-release-x64-$Version-$SourceSha-$RunId-$RunAttempt"
        architecture = 'x64'; vendorGpuAdapters = $false
    }
}

function Get-PackageNames {
    param([string] $Version)
    Assert-CandidateVersion $Version
    "WhatCable-Setup-$Version.exe"
    "WhatCable-$Version.msix"
}

function Get-ReleaseHash {
    param([Parameter(Mandatory)][string] $Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or (Get-Item -LiteralPath $Path).Length -le 0) {
        throw "Missing or empty file: $Path"
    }
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Write-CandidateManifest {
    param([string] $Directory, [System.Collections.IDictionary] $Identity,
        [Parameter(Mandatory)][ValidateSet('signed', 'unsigned')][string] $Status)
    $files = foreach ($name in Get-PackageNames $Identity.version) {
        $path = Join-Path $Directory $name
        Assert-PackageSignature -Path $path -Status $Status
        [ordered]@{ name = $name; sha256 = Get-ReleaseHash $path; signingStatus = $Status }
    }
    [ordered]@{ identity = $Identity; files = @($files) } | ConvertTo-Json -Depth 4 |
        Set-Content -LiteralPath (Join-Path $Directory 'candidate.json') -Encoding utf8NoBOM
}

# Only create three ordinary files, in a NEW temp directory, under trusted basenames.
# Never unpack arbitrary paths, links, actions, or scripts into the checkout or PATH.
function Expand-CandidateArchive {
    param([string] $ZipPath, [string] $Directory, [string] $Version, [Parameter(Mandatory)][string] $ArchiveDigest)
    if ("sha256:$(Get-ReleaseHash $ZipPath)" -cne $ArchiveDigest) { throw 'Downloaded archive digest mismatch.' }
    $names = @('candidate.json') + @(Get-PackageNames $Version)
    $zip = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        if ($zip.Entries.Count -ne $names.Count) { throw 'Unexpected candidate archive contents.' }
        New-Item -ItemType Directory -Path $Directory -ErrorAction Stop | Out-Null
        foreach ($name in $names) {
            # Exact, case-sensitive lookup. Together with the count, this excludes
            # extra/duplicate entries. Never use a ZIP-supplied path for file IO.
            $entry = $zip.GetEntry($name)
            if ($null -eq $entry -or $entry.Length -le 0 -or $entry.Length -gt 1GB -or
                ($name -ceq 'candidate.json' -and $entry.Length -gt 64KB)) {
                throw 'Unexpected candidate archive entry.'
            }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $Directory $name), $false)
        }
    } finally { $zip.Dispose() }
}

# Validate BOTH packages, including the one usually withheld. Return only eligible public files.
# Expected identity, digest(s), and qualification come from OUTSIDE the archive.
function Select-TestedPackages {
    param(
        [string] $Directory, [System.Collections.IDictionary] $Identity, [string] $TestedExeSha256,
        [switch] $IncludeQualifiedMsix, [string] $TestedMsixSha256, [string] $MsixSignerSha256
    )
    $hex = '\A[0-9a-fA-F]{64}\z'
    if ($TestedExeSha256 -cnotmatch $hex) { throw 'An independently tested EXE SHA-256 is required.' }
    if ($IncludeQualifiedMsix -and ($TestedMsixSha256 -cnotmatch $hex -or $MsixSignerSha256 -cnotmatch $hex)) {
        throw 'MSIX opt-in requires the tested MSIX digest and trusted signer fingerprint.'
    }
    if (-not $IncludeQualifiedMsix -and $TestedMsixSha256) { throw 'MSIX digest without widget qualification.' }
    $manifest = Get-Content -LiteralPath (Join-Path $Directory 'candidate.json') -Raw | ConvertFrom-Json -AsHashtable
    foreach ($key in $Identity.Keys) {
        if (-not [object]::Equals($Identity[$key], $manifest.identity[$key])) {
            throw "Candidate identity mismatch: $key"
        }
    }
    $names = @(Get-PackageNames $Identity.version)
    if ($manifest.files -isnot [array] -or $manifest.files.Count -ne $names.Count) { throw 'Invalid candidate file list.' }
    $verified = foreach ($name in $names) {
        $records = @($manifest.files | Where-Object { $_.name -is [string] -and $_.name -ceq $name })
        if ($records.Count -ne 1) { throw "Missing or duplicate manifest entry for $name." }
        $record = $records[0]
        $path = Join-Path $Directory $name
        $hash = Get-ReleaseHash $path
        if (-not [object]::Equals($hash, $record.sha256)) { throw "Candidate hash mismatch: $name" }
        if ($record.signingStatus -isnot [string] -or $record.signingStatus -cnotin @('signed', 'unsigned')) {
            throw "Invalid signing status: $name"
        }
        [pscustomobject]@{ Name = $name; Path = $path; Sha256 = $hash; SigningStatus = $record.signingStatus }
    }
    $exe, $msix = $verified
    if ($exe.SigningStatus -cne $msix.SigningStatus) { throw 'Partially signed candidate.' }
    if ($exe.Sha256 -ine $TestedExeSha256) { throw 'Independently tested EXE digest mismatch.' }
    if ($IncludeQualifiedMsix) {
        if ($msix.SigningStatus -cne 'signed') { throw 'Cannot promote an unsigned MSIX.' }
        if ($msix.Sha256 -ine $TestedMsixSha256) { throw 'Independently tested MSIX digest mismatch.' }
    }
    Assert-PackageSignature -Path $exe.Path -Status $exe.SigningStatus
    if ($IncludeQualifiedMsix) {
        Assert-PackageSignature -Path $msix.Path -Status 'signed' -SignerSha256 $MsixSignerSha256
    }
    $exe
    if ($IncludeQualifiedMsix) { $msix }
}

function Write-PublicChecksums {
    param([object[]] $Packages, [string] $Directory)
    $path = Join-Path $Directory 'SHA256SUMS.txt'
    $lines = foreach ($package in $Packages) { "$($package.Sha256)  $($package.Name)" }
    [IO.File]::WriteAllText($path, ($lines -join "`n") + "`n")
    [pscustomobject]@{ Name = 'SHA256SUMS.txt'; Path = $path; Sha256 = Get-ReleaseHash $path }
}
