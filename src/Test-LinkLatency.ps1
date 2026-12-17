<#
.SYNOPSIS
  Medicion de latencia (min/avg/max), jitter, perdida de paquetes y resolucion DNS.
#>

function Measure-LatencySummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][double[]]$RttMs,
        [Parameter(Mandatory)][int]$SentCount
    )

    $received = $RttMs.Count
    $lossPct = if ($SentCount -gt 0) { [math]::Round((($SentCount - $received) / $SentCount) * 100, 1) } else { 100.0 }

    if ($received -eq 0) {
        return [PSCustomObject]@{
            Target      = $Target
            Sent        = $SentCount
            Received    = 0
            LossPct     = $lossPct
            MinMs       = $null
            AvgMs       = $null
            MaxMs       = $null
            JitterMs    = $null
        }
    }

    $stats = $RttMs | Measure-Object -Minimum -Maximum -Average
    $jitter = [math]::Round($stats.Maximum - $stats.Minimum, 2)

    return [PSCustomObject]@{
        Target   = $Target
        Sent     = $SentCount
        Received = $received
        LossPct  = $lossPct
        MinMs    = [math]::Round($stats.Minimum, 2)
        AvgMs    = [math]::Round($stats.Average, 2)
        MaxMs    = [math]::Round($stats.Maximum, 2)
        JitterMs = $jitter
    }
}

function Test-EndpointLatency {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Target,
        [int]$Count = 5,
        [int]$TimeoutMs = 1500
    )

    $pinger = New-Object System.Net.NetworkInformation.Ping
    $rtts = New-Object System.Collections.Generic.List[double]
    try {
        for ($i = 0; $i -lt $Count; $i++) {
            try {
                $reply = $pinger.Send($Target, $TimeoutMs)
                if ($reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                    $rtts.Add([double]$reply.RoundtripTime)
                }
            } catch {
                # Count failed attempts toward packet loss
            }
        }
    } finally {
        $pinger.Dispose()
    }

    return Measure-LatencySummary -Target $Target -RttMs $rtts.ToArray() -SentCount $Count
}

function Test-DnsResolutionLatency {
    [CmdletBinding()]
    param(
        [string]$Hostname = "cloudflare.com"
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $addrs = [System.Net.Dns]::GetHostAddresses($Hostname)
        $sw.Stop()
        return [PSCustomObject]@{
            Hostname   = $Hostname
            Success    = $true
            ElapsedMs  = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
            ResolvedIp = ($addrs | Select-Object -First 1).IPAddressToString
        }
    } catch {
        $sw.Stop()
        return [PSCustomObject]@{
            Hostname   = $Hostname
            Success    = $false
            ElapsedMs  = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
            ResolvedIp = $null
        }
    }
}
