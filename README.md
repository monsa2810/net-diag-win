# net-diag-win

Toolkit modular en PowerShell para diagnóstico de redes locales, Wi-Fi (2.4 / 5 GHz), latencia, jitter y auditoría de repetidores/BSSIDs en Windows 10/11.

Pensado para tareas reales de **Soporte Técnico N1/N2, Redes LAN/WLAN e Infraestructura IT**: detecta en segundos saturación de canales vecinos, distingue si un equipo está conectado al router principal o a un repetidor/relay (multi-BSSID), evalúa parámetros del adaptador (roaming, escaneo en segundo plano) y exporta reportes reproducibles en Markdown y JSON.

## Características

- **Auditoría de canales y multi-BSSID (`netsh wlan`)**: parsea `show networks mode=bssid` en español e inglés, cuenta radios por canal e identifica canales 2.4 GHz libres (`1`, `6`, `11`).
- **Detección de Repetidores / Relay**: agrupa múltiples BSSIDs bajo un mismo SSID para verificar si un repetidor está activo y a cuál AP está enganchado el cliente.
- **Pruebas de latencia, jitter y DNS**: mide RTT mínimo, promedio, máximo, desviación y pérdida de paquetes contra puerta de enlace (`DefaultGateway`), dispositivos LAN y DNS externo (`1.1.1.1`).
- **Inspección del adaptador e IP**: extrae interfaz activa, IPv4, gateway, servidores DNS y propiedades avanzadas (`FastRoamingSensitivity`, `SmartScan`).
- **Exportación automática**: genera reportes listos para ticket o auditoría en `reports/diag-*.md` y `reports/diag-*.json`.

## Uso rápido

```powershell
# Diagnóstico completo (genera reporte en ./reports)
.\Invoke-NetDiag.ps1

# Personalizar destino externo y cantidad de pings
.\Invoke-NetDiag.ps1 -ExternalTarget "8.8.8.8" -PingCount 8 -OutputDir ".\reports"

# Ejecutar suite de pruebas unitarias (sin modificar configuración del sistema)
.\tests\Run-Tests.ps1
```

## Estructura

```text
net-diag-win/
├── Invoke-NetDiag.ps1          # Punto de entrada CLI
├── src/
│   ├── Get-NetworkSnapshot.ps1 # Colector y parsers de interfaces, canales y adaptador
│   ├── Test-LinkLatency.ps1    # Medición RTT, pérdida, jitter y resolución DNS
│   └── Export-DiagReport.ps1   # Motor de recomendaciones y exportadores MD/JSON
├── tests/
│   └── Run-Tests.ps1           # Pruebas automatizadas de parsers y reglas de diagnóstico
└── reports/
```

## Requisitos

- Windows 10 / 11 con PowerShell 5.1 o PowerShell 7+.
- No requiere permisos de Administrador ni dependencias externas para auditoría de lectura.
