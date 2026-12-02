# Only invoked by the environment-gated manual workflow. Never execute candidate code.
. "$PSScriptRoot/release/Promotion.ps1"
if ($env:GITHUB_REPOSITORY -cne $script:ReleaseRepository -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or
    $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_REF_PROTECTED -ine 'true' -or
    $env:GITHUB_RUN_ATTEMPT -cne '1' -or -not $env:GH_TOKEN) {
    throw 'Promotion requires a fresh approved dispatch on the canonical protected main.'
}
Assert-MaintainerApproval $env:GITHUB_RUN_ID
$coordinates = @{ Version = $env:CANDIDATE_VERSION; SourceSha = $env:CANDIDATE_SHA
    RunId = $env:CANDIDATE_RUN_ID; VerifierSha = $env:GITHUB_SHA }
$identity = Get-TrustedCandidateIdentity @coordinates
$artifact = Get-PinnedArtifact $identity $env:CANDIDATE_ARTIFACT_ID $env:GITHUB_REPOSITORY_ID
$tag = "windows-v$($identity.version)"
Assert-ExistingVersionTag $tag $identity.sourceSha
Assert-ReleaseSlot $tag

$scratch = Join-Path $env:RUNNER_TEMP "windows-promotion-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $scratch | Out-Null
try {
    $zip = Join-Path $scratch 'candidate.zip'
    # Use the ID endpoint, not "latest", a name search, or an artifact-provided URL.
    # pwsh drops Authorization on redirect to GitHub's signed download URL.
    Invoke-WebRequest -Uri "$script:RepoApi/actions/artifacts/$($artifact.id)/zip" -Headers (Get-ReleaseApiHeaders) -OutFile $zip
    $data = Join-Path $scratch 'data'
    Expand-CandidateArchive $zip $data $identity.version $artifact.digest
    if ($env:INCLUDE_QUALIFIED_MSIX -cnotin @('true', 'false')) { throw 'Invalid qualification selection.' }
    $selection = @{ Directory = $data; Identity = $identity; TestedExeSha256 = $env:TESTED_EXE_SHA256
        IncludeQualifiedMsix = ($env:INCLUDE_QUALIFIED_MSIX -ceq 'true')
        TestedMsixSha256 = $env:TESTED_MSIX_SHA256; MsixSignerSha256 = $env:MSIX_SIGNER_SHA256 }
    $packages = @(Select-TestedPackages @selection)
    $assets = $packages + @(Write-PublicChecksums $packages $scratch)
    $notes = New-WindowsReleaseNotes $identity $artifact $packages
    # A rerun/expired or replaced artifact while checking is not the accepted candidate.
    $currentIdentity = Get-TrustedCandidateIdentity @coordinates
    $current = Get-PinnedArtifact $currentIdentity $env:CANDIDATE_ARTIFACT_ID $env:GITHUB_REPOSITORY_ID
    if ($current.digest -cne $artifact.digest) { throw 'Candidate changed during verification.' }
    Publish-NewWindowsRelease -Tag $tag -SourceSha $identity.sourceSha -Notes $notes -Files $assets
} finally {
    Remove-Item -LiteralPath $scratch -Recurse -Force
}
