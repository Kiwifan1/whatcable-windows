function Find-InnoSetupCompiler {
    param(
        [string] $SearchPath = $env:PATH,
        [string[]] $InstallRoots = @(${env:ProgramFiles(x86)}, $env:ProgramFiles)
    )
    # Prefer the explicitly installed compiler on PATH (including Inno 7).
    # Do not resolve relative PATH entries against the packaging workspace.
    foreach ($entry in $SearchPath.Split([IO.Path]::PathSeparator, [StringSplitOptions]::RemoveEmptyEntries)) {
        $directory = [Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"'))
        if ([IO.Path]::IsPathFullyQualified($directory)) {
            $path = [IO.Path]::Combine($directory, 'ISCC.exe')
            if ([IO.File]::Exists($path)) { return $path }
        }
    }
    foreach ($root in $InstallRoots) {
        if (-not $root -or -not [IO.Directory]::Exists($root)) { continue }
        foreach ($directory in Get-ChildItem -LiteralPath $root -Directory -Filter 'Inno Setup *' | Sort-Object Name -Descending) {
            $path = Join-Path $directory.FullName 'ISCC.exe'
            if ([IO.File]::Exists($path)) { return $path }
        }
    }
}
