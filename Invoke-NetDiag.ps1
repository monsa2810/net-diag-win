<#
.SYNOPSIS
  CLI principal de net-diag-win para diagnostico de red Wi-Fi/LAN en Windows.
#>
[CmdletBinding()]
param(
    [string]$ExternalTarget = "1.1.1.1",
    [int]$PingCount = 5,
    [string]$OutputDir = (Join-Path $PSScriptRoot "reports"),
    [switch]$SkipLatency
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "src\Get-NetworkSnapshot.ps1")
. (Join-Path $PSScriptRoot "src\Test-LinkLatency.ps1")
. (Join-Path $PSScriptRoot "src\Export-DiagReport.ps1")

$snapshot = Get-LiveNetworkSnapshot
$latencyResults = @()
$dnsBench = $null

if (-not $SkipLatency) {
    $targets = New-Object System.Collections.Generic.List[string]
    foreach ($a in $snapshot.ActiveAdapters) {
        if ($a.Gateway -and -not $targets.Contains($a.Gateway)) {
            $targets.Add($a.Gateway)
        }
    }
    if ($ExternalTarget -and -not $targets.Contains($ExternalTarget)) {
        $targets.Add($ExternalTarget)
    }

    $latencyResults = @($targets | ForEach-Object { Test-EndpointLatency -Target $_ -Count $PingCount })
    $dnsBench = Test-DnsResolutionLatency
}

$md = Format-DiagMarkdownReport -Snapshot $snapshot -LatencyResults $latencyResults -DnsBenchmark $dnsBench

if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$mdPath = Join-Path $OutputDir "diag-$stamp.md"
$jsonPath = Join-Path $OutputDir "diag-$stamp.json"

Set-Content -Path $mdPath -Value $md -Encoding UTF8
[PSCustomObject]@{
    Snapshot       = $snapshot
    LatencyResults = $latencyResults
    DnsBenchmark   = $dnsBench
    Findings       = @(Get-NetworkFindings -Snapshot $snapshot -LatencyResults $latencyResults)
} | ConvertTo-Json -Depth 6 | Set-Content -Path $jsonPath -Encoding UTF8

Write-Output $md
Write-Host "`nReportes guardados:`n - $mdPath`n - $jsonPath" -ForegroundColor Green
