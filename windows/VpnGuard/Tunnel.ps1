function Select-GuardTunnel($Interfaces, $RouteIds) {
    $ids=@($RouteIds | Sort-Object -Unique)
    if ($ids.Count -ne 1 -or @($RouteIds).Count -ne 2) { throw 'Expected one VPN route for both IPv4 probes. Split tunnel is unsupported.' }
    $match=@($Interfaces | Where-Object {
        $_.ifIndex -eq $ids[0] -and $_.Status -eq 'Up' -and $_.HardwareInterface -eq $false -and
        $_.InterfaceDescription -match 'WireGuard|AmneziaWG|Wintun|sing-box|Happ|\bTUN\b'
    })
    if ($match.Count -ne 1) { throw 'No supported tunnel. Connect WireGuard, AmneziaWG or a compatible TUN. Proxy-only mode is unsupported.' }
    return $match[0]
}
function Get-GuardTunnel {
    $ids=foreach ($ip in '1.1.1.1','208.67.222.222') {
        $route=@(Find-NetRoute -RemoteIPAddress $ip | Where-Object { $_.DestinationPrefix })
        if ($route.Count -ne 1) { throw 'Cannot determine a unique IPv4 route' }
        $route[0].InterfaceIndex
    }
    Select-GuardTunnel @(Get-NetAdapter) $ids
}
