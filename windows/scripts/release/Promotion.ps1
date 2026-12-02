# Trusted verifier only; all paths used in GitHub API requests are constants or
# validated coordinates. Do not fetch a verifier from the candidate run.
. "$PSScriptRoot/Candidate.ps1"
$script:ReleaseRepository = 'Kiwifan1/whatcable-windows'
$script:RepoApi = "https://api.github.com/repos/$script:ReleaseRepository"

function Get-ReleaseApiHeaders {
    @{ Authorization = "Bearer $env:GH_TOKEN"; Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
}

function Get-ReleaseApi {
    param([string] $Resource)
    $result = Invoke-RestMethod -Uri "$script:RepoApi/$Resource" -Headers (Get-ReleaseApiHeaders)
    return ,$result # preserve arrays, including a zero- or one-item page
}

function Assert-MaintainerApproval {
    param([string] $PromotionRunId)
    $reviews = Get-ReleaseApi "actions/runs/$PromotionRunId/approvals"
    foreach ($review in $reviews) {
        if ($review.state -cne 'approved' -or $review.user.type -cne 'User' -or
            -not @($review.environments | Where-Object { $_.name -ceq 'windows-production' }).Count) { continue }
        $login = [uri]::EscapeDataString($review.user.login)
        $permission = Get-ReleaseApi "collaborators/$login/permission"
        if ($permission.role_name -cin @('maintain', 'admin')) { return }
    }
    throw 'No recorded maintain/admin approval for this windows-production deployment.'
}

function Get-TrustedCandidateIdentity {
    param([string] $Version, [string] $SourceSha, [string] $RunId, [string] $VerifierSha)
    Assert-CandidateVersion $Version
    if ($SourceSha -cnotmatch '\A[0-9a-f]{40}\z' -or $RunId -cnotmatch '\A[1-9][0-9]{0,18}\z') {
        throw 'Invalid expected source SHA or run ID.'
    }
    $main = Get-ReleaseApi 'branches/main'
    if ($main.protected -ne $true -or $main.commit.sha -cne $VerifierSha) {
        throw 'Dispatch a new promotion from the current protected main (do not rebuild the tested candidate).'
    }
    if ($VerifierSha -cne $SourceSha) {
        $comparison = Get-ReleaseApi "compare/$SourceSha...$VerifierSha"
        if ($comparison.status -cne 'ahead' -or $comparison.merge_base_commit.sha -cne $SourceSha) {
            throw 'Tested source SHA is not on protected main.'
        }
    }
    $workflow = Get-ReleaseApi 'actions/workflows/windows-release.yml'
    $run = Get-ReleaseApi "actions/runs/$RunId"
    if ($workflow.path -cne '.github/workflows/windows-release.yml' -or $run.workflow_id -ne $workflow.id -or
        $run.path -cne $workflow.path -or [string]$run.id -cne $RunId -or
        $run.repository.full_name -cne $script:ReleaseRepository -or $run.head_repository.full_name -cne $script:ReleaseRepository -or
        $run.status -cne 'completed' -or $run.conclusion -cne 'success' -or
        $run.event -cne 'workflow_dispatch' -or $run.head_branch -cne 'main' -or $run.head_sha -cne $SourceSha) {
        throw 'Run is not the expected successful protected-main windows-release candidate.'
    }
    New-CandidateIdentity -Version $Version -SourceSha $SourceSha -Repository $script:ReleaseRepository `
        -SourceRef 'refs/heads/main' -RefProtected $true -RunId $RunId -RunAttempt ([string]$run.run_attempt)
}

function Get-PinnedArtifact {
    param([System.Collections.IDictionary] $Identity, [string] $ArtifactId, [string] $RepositoryId)
    if ($ArtifactId -cnotmatch '\A[1-9][0-9]{0,18}\z') { throw 'Expected a numeric artifact ID.' }
    $artifact = Get-ReleaseApi "actions/artifacts/$ArtifactId"
    $origin = $artifact.workflow_run
    if ([string]$artifact.id -cne $ArtifactId -or $artifact.expired -ne $false -or
        $artifact.name -cne $Identity.artifactName -or $artifact.digest -cnotmatch '\Asha256:[0-9a-f]{64}\z' -or
        [string]$origin.id -cne $Identity.runId -or $origin.head_sha -cne $Identity.sourceSha -or
        $origin.head_branch -cne 'main' -or [string]$origin.repository_id -cne $RepositoryId -or
        [string]$origin.head_repository_id -cne $RepositoryId) { throw 'Pinned artifact provenance mismatch or artifact expired.' }
    return $artifact
}

function Assert-ExistingVersionTag {
    param([string] $Tag, [string] $SourceSha)
    # Git ref GET fails on absence. Peel annotated as well as lightweight tags.
    $ref = Get-ReleaseApi "git/ref/tags/$Tag"
    if ($ref.ref -cne "refs/tags/$Tag") { throw 'Expected an exact existing version tag.' }
    $target = $ref.object
    for ($i = 0; $target.type -ceq 'tag' -and $i -lt 8; $i++) {
        if ($target.sha -cnotmatch '\A[0-9a-f]{40}\z') { throw 'Invalid tag object SHA.' }
        $target = (Get-ReleaseApi "git/tags/$($target.sha)").object
    }
    if ($target.type -cne 'commit' -or $target.sha -cne $SourceSha) { throw 'Version tag does not point to the tested commit.' }
}

function Assert-ReleaseSlot {
    param([string] $Tag, [string] $OwnDraftId)
    # Includes drafts visible to this writer. An API error is never taken as "no release".
    for ($page = 1; ; $page++) {
        $releases = Get-ReleaseApi "releases?per_page=100&page=$page"
        foreach ($release in $releases) {
            if ($release.tag_name -ieq $Tag -and [string]$release.id -cne $OwnDraftId) {
                throw "A release or draft already exists for $Tag. Refusing to replace or resume it."
            }
        }
        if ($releases.Count -lt 100) { return }
    }
}

function Assert-UploadedAsset {
    param($Receipt, $File)
    if ($Receipt.state -cne 'uploaded' -or $Receipt.name -cne $File.Name -or
        $Receipt.size -ne (Get-Item -LiteralPath $File.Path).Length -or $Receipt.digest -cne "sha256:$($File.Sha256)") {
        throw "GitHub release asset did not verify: $($File.Name)"
    }
}

function New-WindowsReleaseNotes {
    param([System.Collections.IDictionary] $Identity, $Artifact, [object[]] $Packages)
    $distribution = if ($Packages.Count -eq 1) {
        'EXE-only release: the installer provides the tray app and CLI, not widget registration. No MSIX is published.'
    } else {
        'The EXE provides the tray app and CLI, not widget registration. The separately signed, trusted and widget-qualified MSIX is included for packaged installation.'
    }
    @(
        "WhatCable $($Identity.version) was qualified on clean Windows 11 x64. Windows 10 and ARM64 are not qualified. Vendor GPU adapters are disabled."
        'Live UCSI transport is not implemented. Controller detection does not provide live PD, e-marker, alt-mode pin or liquid data.'
        $distribution
        'MSIX publication requires explicit widget qualification and verified publisher trust; unsigned MSIX packages are never release assets.'
        foreach ($file in $Packages) { "$($file.Name): **$($file.SigningStatus)**, SHA-256 $($file.Sha256)." }
        "Source: $script:ReleaseRepository @ $($Identity.sourceSha)."
        "Candidate: run $($Identity.runId), attempt $($Identity.runAttempt), artifact $($Artifact.id) ($($Identity.artifactName))."
        "GitHub artifact archive: $($Artifact.digest). See SHA256SUMS.txt for the public files."
    ) -join "`n`n"
}

function Publish-NewWindowsRelease {
    param([string] $Tag, [string] $SourceSha, [string] $Notes, [object[]] $Files)
    $headers = Get-ReleaseApiHeaders
    Assert-ReleaseSlot $Tag
    Assert-ExistingVersionTag $Tag $SourceSha
    $body = @{ tag_name = $Tag; target_commitish = $SourceSha; name = "WhatCable for Windows $($Tag.Substring(9))"
        body = $Notes; draft = $true } | ConvertTo-Json
    # No release-by-tag updates, no --clobber, no deleting/reusing existing assets.
    $draft = Invoke-RestMethod -Method Post -Uri "$script:RepoApi/releases" -Headers $headers -ContentType 'application/json' -Body $body
    $id = [string]$draft.id
    if ($id -cnotmatch '\A[1-9][0-9]*\z' -or $draft.draft -ne $true -or $draft.tag_name -cne $Tag -or $draft.assets.Count) {
        throw 'GitHub did not create an empty draft for the expected tag.'
    }
    Write-Host "Created private draft ID $id. If interrupted, inspect it manually; retries will not overwrite it."
    foreach ($file in $Files) {
        $name = [uri]::EscapeDataString($file.Name)
        $url = "https://uploads.github.com/repos/$script:ReleaseRepository/releases/$id/assets?name=$name"
        $receipt = Invoke-RestMethod -Method Post -Uri $url -Headers $headers -ContentType 'application/octet-stream' -InFile $file.Path
        Assert-UploadedAsset $receipt $file
    }
    $staged = Get-ReleaseApi "releases/$id"
    if ($staged.draft -ne $true -or $staged.tag_name -cne $Tag -or $staged.assets.Count -ne $Files.Count) {
        throw 'Draft changed during upload; not publishing.'
    }
    foreach ($file in $Files) {
        $found = @($staged.assets | Where-Object { $_.name -ceq $file.Name })
        if ($found.Count -ne 1) { throw 'Missing or duplicate staged asset.' }
        Assert-UploadedAsset $found[0] $file
    }
    Assert-ReleaseSlot $Tag $id
    Assert-ExistingVersionTag $Tag $SourceSha
    # The ONLY PATCH targets the ID returned by our own POST, never an old release.
    # Enforce tag update/deletion restrictions server-side; GitHub has no tag-SHA CAS on release publication.
    $published = Invoke-RestMethod -Method Patch -Uri "$script:RepoApi/releases/$id" -Headers $headers `
        -ContentType 'application/json' -Body '{"draft":false,"make_latest":"legacy"}'
    if ($published.draft -ne $false -or [string]$published.id -cne $id) { throw 'Unexpected publication response.' }
    Write-Host "Published $($published.html_url)"
}
