Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../scripts/ci/Checks.ps1"

function Assert-Rejected {
    param([scriptblock] $Action)
    $rejected = $false
    try { & $Action 6>$null } catch { $rejected = $true }
    if (-not $rejected) { throw 'Expected CI guard to reject invalid input' }
}

$legacy = '{"version":"1","isDesktopMac":false,"ports":[],"thunderboltSwitches":[]}'
$ucsi = '"ucsi":{"available":false,"versionBcd":0,"connectors":[],"unavailable_reason":"UCSI_TRANSPORT_UNAVAILABLE"}'
$snapshot = $legacy.TrimEnd('}') + ",$ucsi," + '"video":[],"thunderbolt":[]}'
Assert-SnapshotJson -Json $legacy -Legacy
Assert-SnapshotJson -Json $snapshot
Assert-SnapshotJson -Json (Get-Content "$PSScriptRoot/WhatCable.Core.Tests/Fixtures/snapshot-golden.json" -Raw) -Legacy
foreach ($invalid in @('', '{}', '[]', 'null', "$snapshot {}", "$snapshot trailing",
    $snapshot.Replace('"ports":[]', '"ports":{}'),
    $snapshot.Replace('"ports":[]', '"ports":[null]'),
    $snapshot.Replace('"isDesktopMac":false', '"isDesktopMac":"false"'),
    $snapshot.Replace('"version":"1"', '"version":""'),
    $snapshot.Replace('"unavailable_reason":"UCSI_TRANSPORT_UNAVAILABLE"', '"unavailable_reason":null'),
    $snapshot.Replace('"available":false', '"available":"false"'),
    $snapshot.Replace('"video":[]', '"video":[{}]'),
    $snapshot.Replace('"thunderbolt":[]', '"thunderbolt":null'),
    $snapshot.Replace('"ports":[]', '"ports":[],'),
    $snapshot.Replace('"ports":[]', '"ports":/*comment*/[]'))) {
    Assert-Rejected { Assert-SnapshotJson -Json $invalid }
}
Assert-Rejected { Assert-SnapshotJson -Json $snapshot -Legacy }
Assert-Rejected { Assert-SnapshotJson -Json $legacy }

$scratch = Join-Path $PSScriptRoot "ci-checks-$([guid]::NewGuid().ToString('N'))"
try {
    $suites = @('WhatCable.Core.Tests', 'WhatCable.Video.Core.Tests', 'WhatCable.Windows.Backend.Tests',
        'WhatCable.Windows.App.Core.Tests', 'WhatCable.Widgets.Core.Tests')
    $trx = @'
<TestRun xmlns="http://microsoft.com/schemas/VisualStudio/TeamTest/2010">
  <Results><UnitTestResult outcome="Passed" /></Results>
  <ResultSummary outcome="Completed">
    <Counters total="1" executed="1" passed="1" failed="0" error="0" timeout="0" aborted="0" notExecuted="0" />
  </ResultSummary>
</TestRun>
'@
    foreach ($suite in $suites) {
        $directory = Join-Path $scratch "$suite/TestResults"
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $directory 'ci-tests.trx') -Value $trx
    }
    Assert-TrxResults -TestsRoot $scratch
    $firstPath = Join-Path $scratch "$($suites[0])/TestResults/ci-tests.trx"
    $withSkip = $trx.Replace('total="1"', 'total="2"').Replace('notExecuted="0"', 'notExecuted="1"').
        Replace('</Results>', '<UnitTestResult outcome="NotExecuted" /></Results>')
    Set-Content -LiteralPath $firstPath -Value $withSkip
    Assert-TrxResults -TestsRoot $scratch
    Set-Content -LiteralPath $firstPath -Value $trx
    foreach ($suite in $suites) {
        $path = Join-Path $scratch "$suite/TestResults/ci-tests.trx"
        foreach ($invalid in @(
            '<TestRun />',
            $trx.Replace('total="1"', 'total="0"').Replace('executed="1"', 'executed="0"').Replace('passed="1"', 'passed="0"'),
            $trx.Replace('executed="1"', 'executed="0"').Replace('passed="1"', 'passed="0"').Replace('notExecuted="0"', 'notExecuted="1"'),
            $trx.Replace('failed="0"', 'failed="1"'),
            $trx.Replace('outcome="Completed"', 'outcome="Failed"'),
            $trx.Replace('outcome="Passed"', 'outcome="Failed"'),
            $trx.Replace('executed="1"', 'executed="bad"'),
            $trx.Replace('<UnitTestResult outcome="Passed" />', '')
        )) {
            Set-Content -LiteralPath $path -Value $invalid
            Assert-Rejected { Assert-TrxResults -TestsRoot $scratch }
        }
        Remove-Item -LiteralPath $path
        Assert-Rejected { Assert-TrxResults -TestsRoot $scratch }
        Set-Content -LiteralPath $path -Value $trx
    }
    $fakeCli = Join-Path $scratch 'fake-cli.ps1'
    Set-Content -LiteralPath $fakeCli -Value "'$snapshot'; exit 17"
    Assert-Rejected { Invoke-CliSnapshotCheck -Executable $fakeCli }
    Set-Content -LiteralPath $fakeCli -Value "'{}'; exit 0"
    Assert-Rejected { Invoke-CliSnapshotCheck -Executable $fakeCli }
    Set-Content -LiteralPath $fakeCli -Value "'$snapshot'; exit 0"
    Invoke-CliSnapshotCheck -Executable $fakeCli
    Set-Content -LiteralPath $fakeCli -Value "'$legacy'; exit 0"
    Invoke-CliSnapshotCheck -Executable $fakeCli -Legacy
    Assert-Rejected { Invoke-CliSnapshotCheck -Executable (Join-Path $scratch 'missing.exe') }
}
finally {
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
Write-Host 'Windows CI guard regression checks passed.'
