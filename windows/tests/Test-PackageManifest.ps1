$ErrorActionPreference = 'Stop'
$prepare = Join-Path $PSScriptRoot '../scripts/Prepare-MsixManifest.ps1'
$sourcePath = Join-Path $PSScriptRoot '../src/WhatCable.Windows.App/Package.appxmanifest'
$source = [System.Xml.XmlDocument]::new()
$source.Load((Resolve-Path $sourcePath).Path)
$temporary = Join-Path ([System.IO.Path]::GetTempPath()) "whatcable-manifest-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $temporary | Out-Null

try {
    $outputPath = Join-Path $temporary 'AppxManifest.xml'
    foreach ($version in @('1.0.1.0', '65535.65535.65535.0')) {
        & $prepare -SourcePath $sourcePath -DestinationPath $outputPath -PackageVersion $version
        $actual = [System.Xml.XmlDocument]::new()
        $actual.Load($outputPath)
        if ($actual.FirstChild.Version -ne '1.0' -or
            $actual.Package.Identity.Version -ne $version -or
            $actual.Package.Identity.ProcessorArchitecture -ne 'x64' -or
            $actual.Package.Applications.Application.Executable -ne 'WhatCable.exe' -or
            $actual.Package.Applications.Application.EntryPoint -ne 'Windows.FullTrustApplication') {
            throw "Incorrect generated manifest for $version."
        }
        $actual.Package.Identity.SetAttribute('Version', $source.Package.Identity.Version)
        $actual.Package.Identity.RemoveAttribute('ProcessorArchitecture')
        $actual.Package.Applications.Application.SetAttribute('Executable', $source.Package.Applications.Application.Executable)
        $actual.Package.Applications.Application.SetAttribute('EntryPoint', $source.Package.Applications.Application.EntryPoint)
        if ($actual.OuterXml -ne $source.OuterXml) {
            throw 'Manifest preparation changed unrelated XML, dependencies, or widget registration.'
        }
    }

    & $prepare -SourcePath $sourcePath -DestinationPath $outputPath -PackageVersion '1.2.3.0' -Publisher 'CN=Release & Test'
    [xml]$signed = Get-Content -LiteralPath $outputPath -Raw
    if ($signed.Package.Identity.Publisher -ne 'CN=Release & Test') {
        throw 'The signing certificate publisher was not preserved correctly.'
    }

    foreach ($invalid in @('1.2.3', '1.2.3.4', '65536.0.0.0')) {
        $rejected = $false
        try {
            & $prepare -SourcePath $sourcePath -DestinationPath $outputPath -PackageVersion $invalid
        } catch {
            $rejected = $true
        }
        if (-not $rejected) { throw "Invalid package version was accepted: $invalid" }
    }
    Write-Host 'Package manifest regression checks passed.'
} finally {
    Remove-Item -LiteralPath $temporary -Recurse -Force
}
