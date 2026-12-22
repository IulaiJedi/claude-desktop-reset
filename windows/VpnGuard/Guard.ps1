param([ValidateSet('Check','On','Off','Status')][string]$Mode='Check',
      [ValidateRange(1,65535)][int]$ServerPort, [switch]$WslOnly,
      [switch]$WindowsOnly, [ipaddress]$ServerAddress, [switch]$PassThru,
      [ValidateSet('UDP','TCP')][string]$Transport='UDP')
$ErrorActionPreference='Stop'
if ($WindowsOnly -and $WslOnly) { throw 'Choose one scope' }
$group='Teamlead-Amnezia-Guard-v1'

$distro='Ubuntu-24.04'
$scriptPath=Join-Path $PSScriptRoot 'guard.sh'
function Invoke-Ubuntu([string]$action) {
    if ($WindowsOnly) { return }
    $linuxPath = wsl.exe -d $distro -e wslpath -u "$scriptPath"
    if ($LASTEXITCODE -ne 0) { throw 'Cannot locate guard.sh' }
    wsl.exe -d $distro -u root -e bash "$linuxPath" $action "$vpnIP"
    if ($LASTEXITCODE -ne 0) { throw "Ubuntu $action failed" }
}
function Remove-GuardRules {
    Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Group -eq $group | Remove-NetFirewallRule
}
if ($Mode -in 'On','Off' -and !$WslOnly) {
    $principal=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run as administrator' }
}
if ($Mode -eq 'Off') {
    if (!$WslOnly) { Remove-GuardRules }
    Invoke-Ubuntu off
    Write-Host 'Guard removed'
    return
}
if ($Mode -eq 'Status') {
    if (!$WslOnly) {
        foreach ($store in 'ActiveStore','PersistentStore') {
            $count=@(Get-NetFirewallRule -PolicyStore $store | Where-Object {
                $_.Group -eq $group -and $_.Enabled -eq 'True' -and $_.Action -eq 'Block' -and $_.Direction -eq 'Outbound'
            }).Count
            Write-Host "$store - $count/7 outbound block rules"
        }
    }
    Invoke-Ubuntu status
    return
}
. "$PSScriptRoot\Tunnel.ps1"
$nic=Get-GuardTunnel
$aliasName=$nic.Name
$vpnIP=@(Get-NetIPAddress -InterfaceIndex $nic.ifIndex -AddressFamily IPv4 | Select-Object -ExpandProperty IPAddress)
if ($vpnIP.Count -ne 1) { throw 'Expected a single tunnel IPv4 address' }
$vpnIP=$vpnIP[0]
Invoke-Ubuntu check | Out-Host
if ($WslOnly) {
    if ($Mode -eq 'On') { Invoke-Ubuntu on }
    return
}
if (Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object { $_.Enabled -ne 'True' -or $_.AllowLocalFirewallRules -eq 'False' }) { throw 'Check firewall policy' }
$hostsFound=@(Get-NetRoute -AddressFamily IPv4 | Where-Object {
    $_.DestinationPrefix -like '*/32' -and $_.NextHop -ne '0.0.0.0' -and $_.InterfaceIndex -ne $nic.ifIndex
} | ForEach-Object { $_.DestinationPrefix.Split('/')[0] } | Sort-Object -Unique)
if ($ServerAddress) {
    $server=$ServerAddress.IPAddressToString
    if ($server -notin $hostsFound) { throw 'No dedicated route to this server outside the tunnel' }
} elseif ($hostsFound.Count -eq 1) {
    $server=$hostsFound[0]
} else { throw 'Cannot identify a unique VPN server route. Supply -ServerAddress and verify the host route.' }
$peerRoute=@(Find-NetRoute -RemoteIPAddress $server | Where-Object { $_.DestinationPrefix })
if ($peerRoute.Count -ne 1 -or $peerRoute[0].InterfaceIndex -notin @(Get-NetAdapter -Physical | Select-Object -ExpandProperty ifIndex)) {
    throw 'The server route must use a physical uplink.'
}
function ConvertTo-Number([string]$ip) {
    $b=([ipaddress]$ip).GetAddressBytes()
    [array]::Reverse($b)
    return [long][BitConverter]::ToUInt32($b,0)
}
function ConvertTo-Address([long]$n) {
    $b=[BitConverter]::GetBytes([uint32]$n)
    [array]::Reverse($b)
    return ([ipaddress]::new($b)).IPAddressToString
}
function Get-Ranges([string]$except) {
    $n=ConvertTo-Number $except
    if ($n -lt 16777216 -or $n -ge 3758096384 -or $except -like '127.*') { throw 'Unexpected address' }
    $start=1L
    foreach ($hole in (@($n,2130706432L) | Sort-Object)) {
        "$(ConvertTo-Address $start)-$(ConvertTo-Address ($hole-1))"
        if ($hole -eq $n) { $start=$hole+1 } else { $start=2147483648L }
    }
    "$(ConvertTo-Address $start)-255.255.255.254"
}
$outside=@(Get-Ranges $vpnIP)
$targets=@(Get-Ranges $server)
$uplinks=@(Get-NetAdapter -Physical | Where-Object { $_.ifIndex -ne $nic.ifIndex } | Select-Object -ExpandProperty Name)
if (!$uplinks.Count) { throw 'No physical uplinks found' }
if (!$ServerPort -and $Mode -eq 'On') { throw 'Supply the tunnel server port' }
if (!$ServerPort) { $ServerPort=51820; Write-Host 'Using example port 51820 for WhatIf only' }
$otherPorts=@()
if ($ServerPort -gt 2) { $otherPorts+="1-$($ServerPort-1)" } elseif ($ServerPort -eq 2) { $otherPorts+='1' }
if ($ServerPort -lt 65534) { $otherPorts+="$($ServerPort+1)-65535" } elseif ($ServerPort -eq 65534) { $otherPorts+='65535' }
$otherProtocol=if ($Transport -eq 'UDP') { 'TCP' } else { 'UDP' }
$rules=@(
    @{LocalAddress=$outside;RemoteAddress=$server;Protocol=$Transport;RemotePort=$otherPorts},
    @{InterfaceAlias=$uplinks;RemoteAddress=$server;Protocol=$Transport;RemotePort=$otherPorts},
    @{InterfaceAlias=$uplinks;RemoteAddress=$targets},
    @{InterfaceAlias=$uplinks;RemoteAddress=$server;Protocol=$otherProtocol},
    @{LocalAddress=$outside;RemoteAddress=$targets},
    @{LocalAddress=$outside;RemoteAddress=$server;Protocol=$otherProtocol},
    @{RemoteAddress='::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff'}
)
Write-Host "Tunnel $aliasName ($vpnIP), $Transport. Only external host route (verify VPN server): $server"
if ($Mode -eq 'Check') {
    foreach ($rule in $rules) {
        New-NetFirewallRule -DisplayName $group -Group $group -Direction Outbound -Action Block -PolicyStore PersistentStore @rule -WhatIf | Out-Null
    }
    if ($PassThru) { return $server }
    Write-Host 'Preflight only. No changes.'
    return
}
if (Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Group -eq $group) { throw 'Already installed. Use Status or Off.' }
if (!$ServerAddress -and (Read-Host "Confirm this is your VPN server by entering its IP") -ne $server) { throw 'Cancelled' }
$i=0
try {
    foreach ($rule in $rules) {
        $i++
        New-NetFirewallRule -Name "$group-$i" -DisplayName "$group-$i" -Group $group -Profile Any -Enabled True -Direction Outbound -Action Block -PolicyStore PersistentStore @rule | Out-Null
    }
    $active=@(Get-NetFirewallRule -Group $group -PolicyStore ActiveStore | Where-Object Enabled -eq True)
    if ($active.Count -ne $rules.Count) { throw 'Firewall rules inactive' }
    Invoke-Ubuntu on
} catch {
    Remove-GuardRules
    throw
}
Write-Host 'Guard installed. Use Guard.ps1 Off to remove.'
