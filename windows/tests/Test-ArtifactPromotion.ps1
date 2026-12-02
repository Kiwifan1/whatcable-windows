# Standalone pwsh tests. No network, release, OS trust store, real signer or installer.
. "$PSScriptRoot/../scripts/release/Promotion.ps1"
. "$PSScriptRoot/../scripts/release/InnoSetup.ps1"

$releaseWorkflow = Get-Content "$PSScriptRoot/../../.github/workflows/windows-release.yml" -Raw
if ($releaseWorkflow -notmatch '(?s)- name: Publish CLI \(self-contained, x64\).*?-p:PublishSingleFile=false\s+-o publish/win-x64' -or
    $releaseWorkflow -notmatch "'whatcable-cli.dll'") {
    throw 'Candidate CLI publish must produce the loose assembly required for version validation.'
}

function Assert-Rejected {
    param([string] $Reason, [scriptblock] $Action)
    try { $null = & $Action }
    catch {
        if ($_.Exception.Message -notlike "*$Reason*") { throw }
        return
    }
    throw "Guard failed to reject: $Reason"
}

# Stub the OS signature reader, not the policy which interprets its result.
$script:fingerprint = 'c' * 64
$script:observed = 'NotSigned'
function Get-AuthenticodeSignature {
    [CmdletBinding()] param([string] $LiteralPath)
    $leaf = [pscustomobject]@{ FixtureHash = $script:fingerprint }
    $leaf | Add-Member ScriptMethod GetCertHashString { param($algorithm) $this.FixtureHash }
    [pscustomobject]@{ Status = $script:observed; SignerCertificate = $leaf }
}

# The only external transports in the production verifier are replaced with fail-closed fakes.
function Invoke-WebRequest { throw 'Unexpected network request in offline test' }
function Get-ReleaseApiHeaders { @{} }
$script:api = @{}
$script:writes = @()
function Invoke-RestMethod {
    param($Uri, $Headers, $Method = 'Get', $ContentType, $Body, $InFile)
    if ($Method -eq 'Get' -and $Uri.StartsWith("$script:RepoApi/")) {
        $key = $Uri.Substring($script:RepoApi.Length + 1)
        if ($script:api.ContainsKey($key)) { return ,$script:api[$key] }
    }
    if ($Method -eq 'Post' -and $Uri -ceq "$script:RepoApi/releases") {
        $request = $Body | ConvertFrom-Json
        if (-not $request.draft -or $request.tag_name -cne $tag -or $request.target_commitish -cne $sha) {
            throw 'Invalid create request'
        }
        $script:writes += 'create draft'
        $draft = @{ id = 401; draft = $true; tag_name = $tag; assets = @() }
        $script:api['releases/401'] = $draft
        $script:api[$listKey] = @($draft)
        return $draft
    }
    if ($Method -eq 'Post' -and $Uri.StartsWith("https://uploads.github.com/repos/$script:ReleaseRepository/releases/401/assets?name=")) {
        $file = Get-Item -LiteralPath $InFile
        $script:writes += $file.Name
        $asset = @{ name = $file.Name; state = 'uploaded'; size = $file.Length; digest = "sha256:$(Get-ReleaseHash $InFile)" }
        $script:api['releases/401'].assets += $asset
        if ($script:race -eq 'release') { $script:api[$listKey] += @{ tag_name = $tag; id = 402 } }
        if ($script:race -eq 'tag') { $script:api["git/ref/tags/$tag"].object.sha = $other }
        if ($script:badReceipt) { $asset.digest = 'wrong' }
        return $asset
    }
    if ($Method -eq 'Patch' -and $Uri -ceq "$script:RepoApi/releases/401") {
        $patch = $Body | ConvertFrom-Json
        if ($patch.draft -ne $false -or $patch.make_latest -cne 'legacy') { throw 'Incorrect publication/Latest policy' }
        $script:writes += 'publish own draft'
        return @{ id = 401; draft = $false; html_url = '(offline simulation)' }
    }
    throw "Unexpected API request in offline test: $Method $Uri"
}

function Add-ZipEntry {
    param($Zip, [string] $Name)
    $writer = [IO.StreamWriter]::new($Zip.CreateEntry($Name).Open())
    try { $writer.Write('fixture bytes') } finally { $writer.Dispose() }
}

$scratch = Join-Path ([IO.Path]::GetTempPath()) "whatcable-promotion-test-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    $version = '1.2.3'
    $sha = 'a' * 40
    $other = 'b' * 40
    $tag = "windows-v$version"
    $repo = $script:ReleaseRepository
    $coords = @{ Version = $version; SourceSha = $sha; RunId = '123'; VerifierSha = $other }
    $api['branches/main'] = @{ protected = $true; commit = @{ sha = $other } }
    $api["compare/$sha...$other"] = @{ status = 'ahead'; merge_base_commit = @{ sha = $sha } }
    $workflow = @{ id = 70; path = '.github/workflows/windows-release.yml' }
    $api['actions/workflows/windows-release.yml'] = $workflow
    $run = @{ workflow_id = 70; path = $workflow.path; id = 123; repository = @{ full_name = $repo }
        head_repository = @{ full_name = $repo }; event = 'workflow_dispatch'; head_branch = 'main'
        head_sha = $sha; status = 'completed'; conclusion = 'success'; run_attempt = 2 }
    $api['actions/runs/123'] = $run
    $identity = Get-TrustedCandidateIdentity @coords
    foreach ($key in @('event', 'head_branch', 'head_sha', 'workflow_id', 'path', 'conclusion', 'status')) {
        $saved = $run[$key]
        $run[$key] = if ($key -eq 'workflow_id') { 71 } else { 'not-expected' }
        Assert-Rejected 'not the expected successful' { Get-TrustedCandidateIdentity @coords }
        $run[$key] = $saved
    }
    $run.head_repository.full_name = 'other/whatcable-windows'
    Assert-Rejected 'not the expected successful' { Get-TrustedCandidateIdentity @coords }
    $run.head_repository.full_name = $repo
    $api['branches/main'].protected = $false
    Assert-Rejected 'current protected main' { Get-TrustedCandidateIdentity @coords }
    $api['branches/main'].protected = $true
    $api["compare/$sha...$other"].status = 'diverged'
    Assert-Rejected 'not on protected main' { Get-TrustedCandidateIdentity @coords }

    $artifact = @{ id = 456; name = $identity.artifactName; digest = "sha256:$('0' * 64)"; expired = $false
        workflow_run = @{ id = 123; head_sha = $sha; head_branch = 'main'; repository_id = 12; head_repository_id = 12 } }
    $api['actions/artifacts/456'] = $artifact
    $null = Get-PinnedArtifact $identity '456' '12'
    $artifact.id = 457
    Assert-Rejected 'artifact provenance mismatch' { Get-PinnedArtifact $identity '456' '12' }
    $artifact.id = 456
    $artifact.workflow_run.id = 124
    Assert-Rejected 'artifact provenance mismatch' { Get-PinnedArtifact $identity '456' '12' }
    $artifact.workflow_run.id = 123
    $artifact.name = $identity.artifactName + '-new'
    Assert-Rejected 'artifact provenance mismatch' { Get-PinnedArtifact $identity '456' '12' }
    $artifact.name = $identity.artifactName
    $artifact.expired = $true
    Assert-Rejected 'artifact expired' { Get-PinnedArtifact $identity '456' '12' }
    $artifact.expired = $false

    # Dispatch alone is insufficient. A second action by the same maintainer
    # is valid IF GitHub admitted their environment review (repo self-review policy).
    $reviewsKey = 'actions/runs/777/approvals'
    $api[$reviewsKey] = @()
    Assert-Rejected 'No recorded' { Assert-MaintainerApproval '777' }
    $dispatcher = [Environment]::GetEnvironmentVariable('GITHUB_ACTOR')
    if (-not $dispatcher) { $dispatcher = 'personal-fork-owner' }
    $review = @{ state = 'approved'; environments = @(@{ name = 'windows-production' }); user = @{ login = $dispatcher; type = 'User' } }
    $api[$reviewsKey] = @($review)
    $permissionKey = "collaborators/$([uri]::EscapeDataString($dispatcher))/permission"
    foreach ($role in @('maintain', 'admin')) {
        $api[$permissionKey] = @{ role_name = $role }
        Assert-MaintainerApproval '777'
    }
    $review.environments[0].name = 'windows-candidate'
    Assert-Rejected 'No recorded' { Assert-MaintainerApproval '777' }
    $review.environments[0].name = 'windows-production'
    $review.state = 'rejected'
    Assert-Rejected 'No recorded' { Assert-MaintainerApproval '777' }
    $review.state = 'approved'
    $api[$permissionKey].role_name = 'write'
    Assert-Rejected 'No recorded' { Assert-MaintainerApproval '777' }

    $refKey = "git/ref/tags/$tag"
    $api[$refKey] = @{ ref = "refs/tags/$tag"; object = @{ type = 'tag'; sha = $other } }
    $api["git/tags/$other"] = @{ object = @{ type = 'commit'; sha = $sha } }
    Assert-ExistingVersionTag $tag $sha
    Assert-Rejected 'does not point' { Assert-ExistingVersionTag $tag $other }
    $api[$refKey].object = @{ type = 'commit'; sha = $sha }
    Assert-ExistingVersionTag $tag $sha
    foreach ($badVersion in @('01.2.3', '1.2.65536', "1.2.3`n", '1.2.3.0', '')) {
        Assert-Rejected 'canonical' { Assert-CandidateVersion $badVersion }
    }

    $innoRoot = Join-Path $scratch 'Program Files'
    $onPath = (New-Item -ItemType Directory -Path (Join-Path $scratch 'Inno 7 on PATH')).FullName
    $six = Join-Path (New-Item -ItemType Directory -Path (Join-Path $innoRoot 'Inno Setup 6') -Force).FullName 'ISCC.exe'
    $seven = Join-Path $onPath 'ISCC.exe'
    $lookup = @{ SearchPath = $onPath; InstallRoots = @($innoRoot) }
    if (Find-InnoSetupCompiler @lookup) { throw 'Found a nonexistent compiler' }
    [IO.File]::WriteAllText($six, 'not executable')
    if ((Find-InnoSetupCompiler @lookup) -cne $six) { throw 'Did not rediscover a newly installed 6.x compiler' }
    [IO.File]::WriteAllText($seven, 'not executable')
    if ((Find-InnoSetupCompiler @lookup) -cne $seven) { throw 'PATH compiler must win over the 6.x fallback' }

    $pfx = Join-Path $scratch 'never-created.pfx'
    if ($null -ne (Initialize-CandidateSigning '' '' $pfx)) { throw 'Empty secret pair should be unsigned' }
    Assert-Rejected 'both signing secrets' { Initialize-CandidateSigning '' 'fixture' $pfx }
    Assert-Rejected 'both signing secrets' { Initialize-CandidateSigning 'Zg==' '' $pfx }
    Assert-Rejected 'both signing secrets' { Initialize-CandidateSigning '  ' '  ' $pfx }
    Assert-Rejected 'not valid base64' { Initialize-CandidateSigning '!' 'fixture' $pfx }
    Assert-Rejected 'could not be opened' { Initialize-CandidateSigning 'Zg==' 'fixture' $pfx }
    if (Test-Path -LiteralPath $pfx) { throw 'Unexpected signing material' }
    $fakeTool = Join-Path $scratch 'fake-signer.ps1'
    Set-Content -LiteralPath $fakeTool -Value 'exit 17'
    Assert-Rejected 'Signing failed' { Invoke-CandidateSign $fakeTool 'fixture.exe' $pfx 'fixture' }
    Set-Content -LiteralPath $fakeTool -Value "if (`$args[0] -eq 'verify') { exit 19 }; exit 0"
    Assert-Rejected 'Signature verification failed' { Invoke-CandidateSign $fakeTool 'fixture.exe' $pfx 'fixture' }
    Set-Content -LiteralPath $fakeTool -Value 'exit 0'
    Invoke-CandidateSign $fakeTool 'fixture.exe' $pfx 'fixture'

    $payload = (New-Item -ItemType Directory -Path (Join-Path $scratch 'packages')).FullName
    $exeName, $msixName = Get-PackageNames $version
    $exe = Join-Path $payload $exeName
    $msix = Join-Path $payload $msixName
    [IO.File]::WriteAllText($exe, 'installer fixture, not executable')
    $zip = [IO.Compression.ZipFile]::Open($msix, 'Create')
    try { Add-ZipEntry $zip 'AppxManifest.xml' } finally { $zip.Dispose() }
    Write-CandidateManifest $payload $identity unsigned
    $candidateZip = Join-Path $scratch 'candidate.zip'
    [IO.Compression.ZipFile]::CreateFromDirectory($payload, $candidateZip)
    $data = Join-Path $scratch 'verified'
    Assert-Rejected 'archive digest mismatch' { Expand-CandidateArchive $candidateZip $data $version "sha256:$('0' * 64)" }
    Expand-CandidateArchive $candidateZip $data $version "sha256:$(Get-ReleaseHash $candidateZip)"
    $argsForTest = @{ Directory = $data; Identity = $identity; TestedExeSha256 = Get-ReleaseHash $exe }
    $packages = @(Select-TestedPackages @argsForTest)
    $sums = Write-PublicChecksums $packages $scratch
    if ($packages.Count -ne 1 -or $packages[0].Name -cne $exeName -or $packages[0].SigningStatus -cne 'unsigned' -or
        [IO.File]::ReadAllText($sums.Path) -cne "$($argsForTest.TestedExeSha256)  $exeName`n") {
        throw 'EXE-only unsigned release or public checksums incorrect'
    }
    $files = $packages + @($sums)
    $notes = New-WindowsReleaseNotes $identity $artifact $packages
    foreach ($text in @('clean Windows 11 x64', 'Live UCSI transport is not implemented', 'EXE-only release',
        '**unsigned**', 'widget qualification and verified publisher trust', "artifact $($artifact.id)", $sha, $packages[0].Sha256)) {
        if (-not $notes.Contains($text)) { throw "Missing public release note: $text" }
    }
    $optIn = @{ IncludeQualifiedMsix = $true; TestedMsixSha256 = Get-ReleaseHash $msix; MsixSignerSha256 = $fingerprint }
    Assert-Rejected 'unsigned MSIX' { Select-TestedPackages @argsForTest @optIn }
    Assert-Rejected 'requires the tested' { Select-TestedPackages @argsForTest -IncludeQualifiedMsix }
    Assert-Rejected 'without widget qualification' { Select-TestedPackages @argsForTest -TestedMsixSha256 $optIn.TestedMsixSha256 }
    $argsForTest.TestedExeSha256 = 'f' * 64
    Assert-Rejected 'tested EXE digest mismatch' { Select-TestedPackages @argsForTest }
    $argsForTest.TestedExeSha256 = Get-ReleaseHash $exe
    $identity.sourceSha = $other
    Assert-Rejected 'identity mismatch: sourceSha' { Select-TestedPackages @argsForTest }
    $identity.sourceSha = $sha
    $localMsix = Join-Path $data $msixName
    Remove-Item -LiteralPath $localMsix
    Assert-Rejected 'Missing or empty file' { Select-TestedPackages @argsForTest }
    [IO.File]::WriteAllText($localMsix, 'tampered withheld MSIX')
    Assert-Rejected 'hash mismatch' { Select-TestedPackages @argsForTest }
    $localExe = Join-Path $data $exeName
    [IO.File]::WriteAllText($localExe, 'different installer')
    Assert-Rejected 'hash mismatch' { Select-TestedPackages @argsForTest }
    Copy-Item -LiteralPath $exe -Destination $localExe -Force

    $badZip = Join-Path $scratch 'bad.zip'
    $zip = [IO.Compression.ZipFile]::Open($badZip, 'Create')
    try { foreach ($entry in @('../outside.ps1', $exeName, $msixName)) { Add-ZipEntry $zip $entry } }
    finally { $zip.Dispose() }
    Assert-Rejected 'Unexpected candidate archive entry' {
        Expand-CandidateArchive $badZip (Join-Path $scratch 'bad') $version "sha256:$(Get-ReleaseHash $badZip)"
    }
    if (Test-Path -LiteralPath (Join-Path $scratch 'outside.ps1')) { throw 'Escaped archive directory' }

    $script:observed = 'Valid'
    Assert-Rejected 'Missing embedded MSIX signature' { Write-CandidateManifest $payload $identity signed }
    $zip = [IO.Compression.ZipFile]::Open($msix, 'Update')
    try { Add-ZipEntry $zip 'AppxSignature.p7x' } finally { $zip.Dispose() }
    Write-CandidateManifest $payload $identity signed
    $argsForTest.Directory = $payload
    $optIn.TestedMsixSha256 = Get-ReleaseHash $msix
    if (@(Select-TestedPackages @argsForTest).Count -ne 1) { throw 'Signed MSIX selected by default' }
    $both = @(Select-TestedPackages @argsForTest @optIn)
    if ($both.Count -ne 2 -or $both[1].Name -cne $msixName) { throw 'Qualified signed opt-in not selected' }
    $optInNotes = New-WindowsReleaseNotes $identity $artifact $both
    if (-not $optInNotes.Contains('widget-qualified MSIX is included') -or $optInNotes.Contains('EXE-only release')) {
        throw 'Public notes do not match the opted-in signed asset set'
    }
    $optIn.MsixSignerSha256 = '0' * 64
    Assert-Rejected 'trusted certificate' { Select-TestedPackages @argsForTest @optIn }
    $optIn.MsixSignerSha256 = $fingerprint
    $optIn.TestedMsixSha256 = '0' * 64
    Assert-Rejected 'tested MSIX digest mismatch' { Select-TestedPackages @argsForTest @optIn }
    $script:observed = 'HashMismatch'
    Assert-Rejected 'Expected Valid signature status' { Select-TestedPackages @argsForTest }

    # Simulate the release API, including a competing release and a bad server-side digest.
    $listKey = 'releases?per_page=100&page=1'
    $api[$listKey] = @(@{ tag_name = $tag; id = 400 })
    $publish = @{ Tag = $tag; SourceSha = $sha; Notes = 'offline simulation'; Files = $files }
    Assert-Rejected 'already exists' { Publish-NewWindowsRelease @publish }
    if ($writes.Count) { throw 'Touched an existing release' }
    $api[$listKey] = @()
    $script:race = ''
    $script:badReceipt = $true
    Assert-Rejected 'asset did not verify' { Publish-NewWindowsRelease @publish }
    $script:badReceipt = $false
    $api[$listKey] = @()
    $script:race = 'release'
    Assert-Rejected 'already exists' { Publish-NewWindowsRelease @publish }
    $api[$listKey] = @()
    $script:race = 'tag'
    Assert-Rejected 'does not point' { Publish-NewWindowsRelease @publish }
    $api[$refKey].object.sha = $sha
    if ('publish own draft' -in $writes) { throw 'Made an unverified draft public' }
    $script:race = ''
    $api[$listKey] = @()
    $script:writes = @()
    Publish-NewWindowsRelease @publish
    if (($writes -join ',') -cne "create draft,$exeName,SHA256SUMS.txt,publish own draft") { throw 'Wrong simulated release operations' }
} finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force
}
Write-Host 'Offline Windows candidate and promotion checks passed.'
