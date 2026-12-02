[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$SourcePath,
    [Parameter(Mandatory)]
    [string]$DestinationPath,
    [Parameter(Mandatory)]
    [ValidatePattern('^\d+\.\d+\.\d+\.0$')]
    [string]$PackageVersion,
    [string]$Publisher
)

$ErrorActionPreference = 'Stop'
$version = [version]::Parse($PackageVersion)
if ($version.Major -gt 65535 -or $version.Minor -gt 65535 -or $version.Build -gt 65535) {
    throw "Package version components must not exceed 65535: $PackageVersion"
}

$manifest = [System.Xml.XmlDocument]::new()
$manifest.Load((Resolve-Path -LiteralPath $SourcePath).Path)
$ns = [System.Xml.XmlNamespaceManager]::new($manifest.NameTable)
$ns.AddNamespace('appx', 'http://schemas.microsoft.com/appx/manifest/foundation/windows10')
$identity = $manifest.SelectSingleNode('/appx:Package/appx:Identity', $ns)
$application = $manifest.SelectSingleNode('/appx:Package/appx:Applications/appx:Application', $ns)
if ($null -eq $identity -or $null -eq $application) {
    throw 'The package manifest must contain an Identity and an Application.'
}

$identity.SetAttribute('Version', $PackageVersion)
$identity.SetAttribute('ProcessorArchitecture', 'x64')
if ($Publisher) {
    $identity.SetAttribute('Publisher', $Publisher)
}
# Raw makeappx packaging does not expand MSBuild manifest tokens.
$application.SetAttribute('Executable', 'WhatCable.exe')
$application.SetAttribute('EntryPoint', 'Windows.FullTrustApplication')
if ($manifest.OuterXml -match '\$target[^$]*\$') {
    throw 'Unresolved MSBuild tokens remain in the package manifest.'
}
$manifest.Save($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestinationPath))
