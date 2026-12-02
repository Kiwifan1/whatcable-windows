Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-TrxResults {
    param([Parameter(Mandatory)][string] $TestsRoot)

    $suites = @(
        'WhatCable.Core.Tests'
        'WhatCable.Video.Core.Tests'
        'WhatCable.Windows.Backend.Tests'
        'WhatCable.Windows.App.Core.Tests'
        'WhatCable.Widgets.Core.Tests'
    )
    foreach ($suite in $suites) {
        $path = Join-Path $TestsRoot "$suite/TestResults/ci-tests.trx"
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "$suite did not produce $path"
        }
        [xml] $trx = Get-Content -LiteralPath $path -Raw
        $ns = [System.Xml.XmlNamespaceManager]::new($trx.NameTable)
        $ns.AddNamespace('t', 'http://microsoft.com/schemas/VisualStudio/TeamTest/2010')
        $summary = $trx.SelectSingleNode('/t:TestRun/t:ResultSummary', $ns)
        $counters = $trx.SelectSingleNode('/t:TestRun/t:ResultSummary/t:Counters', $ns)
        if ($null -eq $summary -or $null -eq $counters -or $summary.outcome -notin @('Completed', 'Passed')) {
            throw "$suite has missing or unsuccessful TRX summary"
        }
        $counts = @{}
        foreach ($name in @('total', 'executed', 'passed', 'failed', 'error', 'timeout', 'aborted', 'notExecuted')) {
            [int] $value = 0
            if (-not [int]::TryParse($counters.GetAttribute($name), [ref] $value) -or $value -lt 0) {
                throw "$suite has invalid TRX counter $name"
            }
            $counts[$name] = $value
        }
        if ($counts.executed -le 0 -or $counts.passed -ne $counts.executed -or
            $counts.total -ne ($counts.executed + $counts.notExecuted) -or
            ($counts.failed + $counts.error + $counts.timeout + $counts.aborted) -ne 0) {
            throw "$suite did not execute a nonempty, successful test run"
        }
        $passed = $trx.SelectNodes('/t:TestRun/t:Results/t:UnitTestResult[@outcome="Passed"]', $ns)
        $results = $trx.SelectNodes('/t:TestRun/t:Results/t:UnitTestResult', $ns)
        $unsuccessful = $trx.SelectNodes('/t:TestRun/t:Results/t:UnitTestResult[@outcome!="Passed" and @outcome!="NotExecuted"]', $ns)
        if ($passed.Count -ne $counts.passed -or $results.Count -ne $counts.total -or $unsuccessful.Count -ne 0) {
            throw "$suite TRX results do not match its successful counters"
        }
        Write-Host "${suite}: $($counts.executed) tests executed"
    }
}

function Assert-SnapshotJson {
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string] $Json,
        [switch] $Legacy
    )

    # JsonDocument rejects comments, trailing commas, empty output, and multiple documents.
    $document = [System.Text.Json.JsonDocument]::Parse($Json)
    try {
        $schema = @'
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "type": "object",
  "required": ["version", "isDesktopMac", "ports", "thunderboltSwitches"],
  "additionalProperties": false,
  "properties": {
    "version": { "type": "string", "minLength": 1 },
    "isDesktopMac": { "type": "boolean" },
    "adapter": { "type": "object" },
    "ports": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["name", "className", "connectionActive", "pdCapable", "status", "headline", "subtitle", "bullets", "powerSources"],
        "properties": {
          "name": { "type": "string" },
          "className": { "type": "string" },
          "connectionActive": { "type": "boolean" },
          "pdCapable": { "type": "boolean" },
          "status": { "type": "string" },
          "headline": { "type": "string" },
          "subtitle": { "type": "string" },
          "bullets": { "type": "array", "items": { "type": "string" } },
          "powerSources": { "type": "array", "items": { "type": "object" } }
        }
      }
    },
    "thunderboltSwitches": { "type": "array", "items": { "type": "object" } },
    "ucsi": {
      "type": "object",
      "required": ["available", "versionBcd", "connectors"],
      "properties": {
        "available": { "type": "boolean" },
        "versionBcd": { "type": "integer" },
        "connectors": { "type": "array", "items": { "type": "object" } },
        "unavailable_reason": { "type": "string", "minLength": 1 }
      },
      "if": { "properties": { "available": { "const": false } } },
      "then": { "required": ["unavailable_reason"] }
    },
    "video": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["port", "diagnostic"],
        "properties": {
          "port": { "type": "object" },
          "diagnostic": { "type": "object" }
        }
      }
    },
    "thunderbolt": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["instanceId", "enumerationIndex", "perLaneSpeedsAvailable"],
        "properties": {
          "instanceId": { "type": "string" },
          "enumerationIndex": { "type": "integer" },
          "perLaneSpeedsAvailable": { "type": "boolean" }
        }
      }
    }
  }
}
'@
        if (-not (Test-Json -Json $Json -Schema $schema -ErrorAction Stop)) {
            throw 'Snapshot does not match the CLI schema'
        }
        foreach ($section in @('ucsi', 'video', 'thunderbolt')) {
            $value = [System.Text.Json.JsonElement]::new()
            $present = $document.RootElement.TryGetProperty($section, [ref] $value)
            if ($present -eq $Legacy.IsPresent) {
                throw "Snapshot section '$section' presence is incorrect for legacy=$Legacy"
            }
        }
    }
    finally {
        $document.Dispose()
    }
}

function Invoke-CliSnapshotCheck {
    param(
        [Parameter(Mandatory)][string] $Executable,
        [switch] $Legacy
    )
    if (-not (Test-Path -LiteralPath $Executable -PathType Leaf)) {
        throw "CLI executable not found: $Executable"
    }
    $arguments = @('snapshot', '--json')
    if ($Legacy) { $arguments += '--legacy' }
    $output = & $Executable @arguments
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "CLI snapshot (legacy=$Legacy) exited with $exitCode"
    }
    Assert-SnapshotJson -Json ($output -join "`n") -Legacy:$Legacy
}

function Invoke-CliSupportReportCheck {
    param([Parameter(Mandatory)][string] $Executable)

    $PSNativeCommandUseErrorActionPreference = $false
    foreach ($invalid in @('support-report --legacy', 'snapshot --redact', 'snapshot support-report')) {
        $arguments = $invalid.Split(' ')
        $output = & $Executable @arguments 2>$null
        if ($LASTEXITCODE -eq 0 -or $output) { throw "Invalid invocation '$invalid' must not emit a snapshot" }
    }

    $output = & $Executable support-report
    if ($LASTEXITCODE -ne 0) { throw "support-report exited with $LASTEXITCODE" }
    $support = ($output -join "`n") | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    $keys = @('schemaVersion', 'appVersion', 'ucsi', 'ports', 'displays', 'thunderboltDeviceCount')
    if ((Compare-Object $keys @($support.Keys)) -or $support.schemaVersion -ne 1 -or
        $support.ports -isnot [array] -or $support.displays -isnot [array]) {
        throw 'Unexpected support-report contract'
    }
}
