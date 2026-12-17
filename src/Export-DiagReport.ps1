<#
.SYNOPSIS
  Motor de diagnostico y exportacion de reportes en Markdown y JSON.
#>

function Get-NetworkFindings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Snapshot,
        [AllowEmptyCollection()][object[]]$LatencyResults = @()
    )

    $findings = New-Object System.Collections.Generic.List[string]
    $wlan = $Snapshot.WlanInterface

    if ($wlan -and $wlan.Channel) {
        $ch = [int]$wlan.Channel
        $chKey = "$ch"
        $countOnCh = 0
        if ($Snapshot.ChannelCongestion.ChannelCounts.Contains($chKey)) {
            $countOnCh = [int]$Snapshot.ChannelCongestion.ChannelCounts[$chKey]
        }
        $rec = $Snapshot.ChannelCongestion.Recommended24Ghz
        if ($countOnCh -ge 3 -and $rec -and $rec -ne $ch) {
            $findings.Add("Canal $ch saturado ($countOnCh radios visibles). Considerar migrar el AP al canal $rec (menor congestion).")
        }
    }

    if ($wlan -and $wlan.SSID) {
        $sameSsidBssids = @($Snapshot.VisibleBssids | Where-Object { $_.SSID -eq $wlan.SSID })
        if ($sameSsidBssids.Count -gt 1) {
            $findings.Add("Multi-BSSID detectado en '$($wlan.SSID)' ($($sameSsidBssids.Count) nodos: posible router + repetidor/relay).")
        }
    }

    foreach ($prop in @($Snapshot.AdapterAdvanced)) {
        if ($prop.Keyword -eq "FastRoamingSensitivity" -and $prop.Value -match 'Disable') {
            $findings.Add("FastRoamingSensitivity esta deshabilitado ($($prop.Value)); en redes con repetidor conviene usar sensibilidad media.")
        }
        if ($prop.Keyword -eq "SmartScan" -and $prop.Value -eq "Disable") {
            $findings.Add("SmartScan (Multimedia/Gaming Environment) esta en Disable; puede causar picos de latencia por escaneo en segundo plano.")
        }
    }

    foreach ($lat in $LatencyResults) {
        if ($lat.LossPct -gt 0) {
            $findings.Add("Perdida de paquetes hacia $($lat.Target): $($lat.LossPct)% ($($lat.Received)/$($lat.Sent)).")
        }
        if ($null -ne $lat.JitterMs -and $lat.JitterMs -ge 50) {
            $findings.Add("Jitter elevado hacia $($lat.Target): $($lat.JitterMs) ms (min $($lat.MinMs) ms / max $($lat.MaxMs) ms).")
        }
    }

    if ($findings.Count -eq 0) {
        $findings.Add("Sin anomalias criticas detectadas en enlace local, canales ni latencia.")
    }

    return $findings.ToArray()
}

function Format-DiagMarkdownReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Snapshot,
        [AllowEmptyCollection()][object[]]$LatencyResults = @(),
        $DnsBenchmark = $null
    )

    $findings = Get-NetworkFindings -Snapshot $Snapshot -LatencyResults $LatencyResults
    $wlan = $Snapshot.WlanInterface
    $sb = New-Object System.Text.StringBuilder

    [void]$sb.AppendLine("# Reporte de Diagnostico de Red - $($Snapshot.ComputerName)")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("- **Fecha:** $($Snapshot.CapturedAt)")
    if ($wlan -and $wlan.SSID) {
        [void]$sb.AppendLine("- **Wi-Fi conectado:** $($wlan.SSID) (BSSID: $($wlan.BSSID) | Canal: $($wlan.Channel) | Senal: $($wlan.SignalPct)% | Tx/Rx: $($wlan.TxMbps)/$($wlan.RxMbps) Mbps)")
    }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## Adaptadores Activos")
    [void]$sb.AppendLine("| Interfaz | IPv4 | Gateway | DNS | Link |")
    [void]$sb.AppendLine("| :--- | :--- | :--- | :--- | :--- |")
    foreach ($a in $Snapshot.ActiveAdapters) {
        $dnsStr = ($a.DnsServers -join ", ")
        [void]$sb.AppendLine("| $($a.InterfaceAlias) | $($a.IPv4Address) | $($a.Gateway) | $dnsStr | $($a.LinkSpeed) |")
    }

    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## Congestion de Canales 2.4 GHz")
    $chParts = foreach ($ch in @(1, 3, 6, 9, 11)) {
        $chKey = "$ch"
        $c = if ($Snapshot.ChannelCongestion.ChannelCounts.Contains($chKey)) { $Snapshot.ChannelCongestion.ChannelCounts[$chKey] } else { 0 }
        "CH ${ch}: $c"
    }
    [void]$sb.AppendLine("- Conteo clave: $($chParts -join ' | ')")
    [void]$sb.AppendLine("- Canales principales libres (1/6/11): $(if ($Snapshot.ChannelCongestion.Free24GhzPrimary.Count -gt 0) { $Snapshot.ChannelCongestion.Free24GhzPrimary -join ', ' } else { 'Ninguno' })")
    [void]$sb.AppendLine("- Canal recomendado: **CH $($Snapshot.ChannelCongestion.Recommended24Ghz)**")

    if ($LatencyResults.Count -gt 0) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("## Latencia y Perdida")
        [void]$sb.AppendLine("| Destino | Perdida | Min (ms) | Prom (ms) | Max (ms) | Jitter (ms) |")
        [void]$sb.AppendLine("| :--- | :---: | :---: | :---: | :---: | :---: |")
        foreach ($l in $LatencyResults) {
            [void]$sb.AppendLine("| $($l.Target) | $($l.LossPct)% | $($l.MinMs) | $($l.AvgMs) | $($l.MaxMs) | $($l.JitterMs) |")
        }
    }

    if ($DnsBenchmark) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("- **Benchmark DNS ($($DnsBenchmark.Hostname)):** Success=$($DnsBenchmark.Success) | Tiempo=$($DnsBenchmark.ElapsedMs) ms | IP=$($DnsBenchmark.ResolvedIp)")
    }

    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## Hallazgos y Recomendaciones")
    foreach ($f in $findings) {
        [void]$sb.AppendLine("- $f")
    }

    return $sb.ToString()
}
