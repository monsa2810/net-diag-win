<#
.SYNOPSIS
  Pruebas unitarias autonomas para parsers de net-diag-win y reglas de diagnostico.
#>

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

. (Join-Path $root "src\Get-NetworkSnapshot.ps1")
. (Join-Path $root "src\Test-LinkLatency.ps1")
. (Join-Path $root "src\Export-DiagReport.ps1")

$passed = 0
function Assert-Equal($Actual, $Expected, [string]$Name) {
    if ($Actual -ne $Expected) {
        throw "FAIL [$Name]: expected '$Expected', got '$Actual'"
    }
    $script:passed++
    Write-Host "  PASS: $Name" -ForegroundColor Green
}

Write-Host "Running net-diag-win unit tests..." -ForegroundColor Cyan

# 1. Spanish netsh interface parser
$sampleIface = @(
    "    Nombre                 : Wi-Fi",
    "    Descripción            : 802.11n Wireless LAN Card",
    "    Estado                 : conectado",
    "    SSID                   : ABAULTRAWIFIBE90",
    "    BSSID                  : 98:f9:cc:16:57:2e",
    "    Tipo de radio          : 802.11n",
    "    Autenticación          : WPA2-Personal",
    "    Canal                  : 1",
    "    Velocidad de recepción (Mbps)   : 600",
    "    Velocidad de transmisión (Mbps) : 72",
    "    Señal                           : 100%"
)
$parsedIface = ConvertFrom-WlanInterfaceOutput -Lines $sampleIface
Assert-Equal $parsedIface.SSID "ABAULTRAWIFIBE90" "Interface SSID parsed"
Assert-Equal $parsedIface.BSSID "98:f9:cc:16:57:2e" "Interface BSSID normalized"
Assert-Equal $parsedIface.Channel 1 "Interface Channel parsed"
Assert-Equal $parsedIface.TxMbps 72 "Interface TxMbps parsed"

# 2. Multi-BSSID repeater detection & channel congestion
$sampleNets = @(
    "SSID 1 : ABAULTRAWIFIBE90",
    "    Autenticación           : WPA2-Personal",
    "    BSSID 1             : 48:12:8f:c0:be:98",
    "         Señal              : 96%",
    "         Tipo de radio      : 802.11n",
    "         Canal              : 1",
    "    BSSID 2             : 98:f9:cc:16:57:2e",
    "         Señal              : 100%",
    "         Tipo de radio      : 802.11n",
    "         Canal              : 1",
    "SSID 2 : SmartTV",
    "    Authentication          : WPA2-Personal",
    "    BSSID 1             : 66:57:25:9a:3e:25",
    "         Signal             : 88%",
    "         Radio type         : 802.11n",
    "         Channel            : 1"
)
$bssids = @(ConvertFrom-WlanNetworksOutput -Lines $sampleNets)
Assert-Equal $bssids.Count 3 "Multi-BSSID + EN/ES parser extracted 3 radios"

$cong = Get-ChannelCongestionSummary -BssidEntries $bssids
Assert-Equal $cong.ChannelCounts["1"] 3 "Channel 1 counts 3 colliding radios"
Assert-Equal $cong.ChannelCounts["6"] 0 "Channel 6 is empty"
Assert-Equal $cong.Recommended24Ghz 6 "Recommends cleanest primary 2.4GHz channel (CH 6)"

# 3. Latency jitter & packet loss calculation
$lat = Measure-LatencySummary -Target "1.1.1.1" -RttMs @(55, 62, 1738) -SentCount 4
Assert-Equal $lat.LossPct 25 "Packet loss 1/4 = 25%"
Assert-Equal $lat.JitterMs 1683 "Jitter calculates max-min accurately"

# 4. Findings generation
$mockSnap = [PSCustomObject]@{
    ComputerName      = "TEST-PC"
    CapturedAt        = "2026-12-17T00:00:00Z"
    ActiveAdapters    = @()
    WlanInterface     = $parsedIface
    VisibleBssids     = $bssids
    ChannelCongestion = $cong
    AdapterAdvanced   = @(
        [PSCustomObject]@{ Keyword = "FastRoamingSensitivity"; Name = "Roaming"; Value = "6.Disable" },
        [PSCustomObject]@{ Keyword = "SmartScan"; Name = "SmartScan"; Value = "Disable" }
    )
}
$findings = @(Get-NetworkFindings -Snapshot $mockSnap -LatencyResults @($lat))
Assert-Equal ($findings.Count -ge 4) $true "Findings detect saturated channel, multi-BSSID, roaming disabled, and jitter"

Write-Host "`nAll $passed net-diag-win tests passed!" -ForegroundColor Green
