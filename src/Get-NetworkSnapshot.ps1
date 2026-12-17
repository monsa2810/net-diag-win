<#
.SYNOPSIS
  Funciones de recoleccion y parseo de adaptadores, redes Wi-Fi y congestion de canales.
#>

function ConvertFrom-WlanInterfaceOutput {
    [CmdletBinding()]
    param(
        [AllowEmptyString()][AllowEmptyCollection()][string[]]$Lines = @()
    )

    $info = [ordered]@{
        InterfaceName = $null
        Description   = $null
        State         = $null
        SSID          = $null
        BSSID         = $null
        RadioType     = $null
        Authentication = $null
        Channel       = $null
        RxMbps        = $null
        TxMbps        = $null
        SignalPct     = $null
    }

    foreach ($line in $Lines) {
        if ($line -match '^\s*(?:Nombre|Name)\s*:\s*(.+)$' -and -not $info.InterfaceName) {
            $info.InterfaceName = $matches[1].Trim()
        } elseif ($line -match '^\s*(?:Descripci[oó]n|Description)\s*:\s*(.+)$') {
            $info.Description = $matches[1].Trim()
        } elseif ($line -match '^\s*(?:Estado|State)\s*:\s*(.+)$' -and -not $info.State) {
            $info.State = $matches[1].Trim()
        } elseif ($line -match '^\s*SSID\s*:\s*(.+)$') {
            $info.SSID = $matches[1].Trim()
        } elseif ($line -match '^\s*BSSID\s*:\s*([0-9a-fA-F:]+)') {
            $info.BSSID = $matches[1].Trim().ToLowerInvariant()
        } elseif ($line -match '^\s*(?:Tipo de radio|Radio type)\s*:\s*(.+)$') {
            $info.RadioType = $matches[1].Trim()
        } elseif ($line -match '^\s*(?:Autenticaci[oó]n|Authentication)\s*:\s*(.+)$') {
            $info.Authentication = $matches[1].Trim()
        } elseif ($line -match '^\s*(?:Canal|Channel)\s*:\s*(\d+)') {
            $info.Channel = [int]$matches[1]
        } elseif ($line -match '^\s*(?:Velocidad de recepci[oó]n|Receive rate).*:\s*([\d.]+)') {
            $info.RxMbps = [double]$matches[1]
        } elseif ($line -match '^\s*(?:Velocidad de transmisi[oó]n|Transmit rate).*:\s*([\d.]+)') {
            $info.TxMbps = [double]$matches[1]
        } elseif ($line -match '^\s*(?:Se[nñ]al|Signal)\s*:\s*(\d+)%') {
            $info.SignalPct = [int]$matches[1]
        }
    }

    return [PSCustomObject]$info
}

function ConvertFrom-WlanNetworksOutput {
    [CmdletBinding()]
    param(
        [AllowEmptyString()][AllowEmptyCollection()][string[]]$Lines = @()
    )

    $entries = New-Object System.Collections.Generic.List[object]
    $currentSsid = $null
    $currentAuth = $null
    $currentBssid = $null
    $currentSignal = $null
    $currentRadio = $null

    foreach ($line in $Lines) {
        if ($line -match '^\s*SSID\s+\d+\s*:\s*(.*)$') {
            $name = $matches[1].Trim()
            $currentSsid = if ($name) { $name } else { "<hidden>" }
            $currentAuth = $null
            $currentBssid = $null
            $currentSignal = $null
            $currentRadio = $null
        } elseif ($line -match '^\s*(?:Autenticaci[oó]n|Authentication)\s*:\s*(.+)$') {
            $currentAuth = $matches[1].Trim()
        } elseif ($line -match '^\s*BSSID\s+\d+\s*:\s*([0-9a-fA-F:]+)') {
            $currentBssid = $matches[1].Trim().ToLowerInvariant()
            $currentSignal = $null
            $currentRadio = $null
        } elseif ($line -match '^\s*(?:Se[nñ]al|Signal)\s*:\s*(\d+)%') {
            $currentSignal = [int]$matches[1]
        } elseif ($line -match '^\s*(?:Tipo de radio|Radio type)\s*:\s*(.+)$') {
            $currentRadio = $matches[1].Trim()
        } elseif ($line -match '^\s*(?:Canal|Channel)\s*:\s*(\d+)') {
            if ($currentSsid -and $currentBssid) {
                $entries.Add([PSCustomObject]@{
                    SSID           = $currentSsid
                    Authentication = $currentAuth
                    BSSID          = $currentBssid
                    SignalPct      = $currentSignal
                    RadioType      = $currentRadio
                    Channel        = [int]$matches[1]
                })
            }
        }
    }

    return $entries.ToArray()
}

function Get-ChannelCongestionSummary {
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()][object[]]$BssidEntries = @()
    )

    $counts = [ordered]@{}
    foreach ($ch in 1..11) { $counts["$ch"] = 0 }

    foreach ($entry in $BssidEntries) {
        if ($null -ne $entry.Channel -and $entry.Channel -ge 1 -and $entry.Channel -le 14) {
            $chKey = "$($entry.Channel)"
            if (-not $counts.Contains($chKey)) { $counts[$chKey] = 0 }
            $counts[$chKey]++
        }
    }

    $nonOverlapping = @(1, 6, 11)
    $freeNonOverlapping = @($nonOverlapping | Where-Object { $counts["$_"] -eq 0 })
    $leastCrowded = ($nonOverlapping | Sort-Object { $counts["$_"] }, { $_ } | Select-Object -First 1)

    return [PSCustomObject]@{
        ChannelCounts         = $counts
        Free24GhzPrimary      = $freeNonOverlapping
        Recommended24Ghz      = $leastCrowded
    }
}

function Get-LiveNetworkSnapshot {
    [CmdletBinding()]
    param()

    $adapters = @(Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq "Up" } | ForEach-Object {
        [PSCustomObject]@{
            InterfaceAlias = $_.InterfaceAlias
            IPv4Address    = ($_.IPv4Address | Select-Object -First 1).IPAddress
            Gateway        = ($_.IPv4DefaultGateway | Select-Object -First 1).NextHop
            DnsServers     = @($_.DnsServer | Where-Object { $_.AddressFamily -eq 2 } | Select-Object -ExpandProperty ServerAddresses)
            LinkSpeed      = $_.NetAdapter.LinkSpeed
        }
    })

    $wlanIfaceRaw = @(netsh wlan show interfaces 2>$null)
    $wlanInfo = ConvertFrom-WlanInterfaceOutput -Lines $wlanIfaceRaw

    $wlanNetsRaw = @(netsh wlan show networks mode=bssid 2>$null)
    $bssids = @(ConvertFrom-WlanNetworksOutput -Lines $wlanNetsRaw)
    $congestion = Get-ChannelCongestionSummary -BssidEntries $bssids

    $advProps = @()
    if ($wlanInfo.InterfaceName) {
        $advProps = @(Get-NetAdapterAdvancedProperty -Name $wlanInfo.InterfaceName -ErrorAction SilentlyContinue |
            Where-Object { $_.RegistryKeyword -in @("FastRoamingSensitivity", "SmartScan", "CountryRegion") } |
            ForEach-Object {
                [PSCustomObject]@{
                    Keyword = $_.RegistryKeyword
                    Name    = $_.DisplayName
                    Value   = $_.DisplayValue
                }
            })
    }

    return [PSCustomObject]@{
        CapturedAt        = (Get-Date).ToString("o")
        ComputerName      = $env:COMPUTERNAME
        ActiveAdapters    = $adapters
        WlanInterface     = $wlanInfo
        VisibleBssids     = $bssids
        ChannelCongestion = $congestion
        AdapterAdvanced   = $advProps
    }
}
