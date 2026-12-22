$ErrorActionPreference='Stop'
$windows=Split-Path $PSScriptRoot -Parent
$guard=Join-Path $windows VpnGuard
foreach ($file in @("$windows\Start.ps1") + @(Get-ChildItem -LiteralPath $guard -Filter '*.ps1' | ForEach-Object FullName)) {
    $errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile($file,[ref]$null,[ref]$errors)
    if ($errors) { throw "$file $errors" }
}
. "$guard\Setup.ps1"
. "$guard\Tunnel.ps1"
foreach ($kind in 'WireGuard Tunnel','AmneziaWG','Wintun Userspace Tunnel','Happ TUN') {
    $nic=[pscustomobject]@{ifIndex=23;Name='Custom';InterfaceDescription=$kind;HardwareInterface=$false;Status='Up'}
    if ((Select-GuardTunnel @($nic) @(23,23)).Name -ne 'Custom') { throw 'adapter' }
}
foreach ($case in @(@(23,12),@(12,12))) {
    $blocked=$false
    try { Select-GuardTunnel @($nic) $case | Out-Null } catch { $blocked=$true }
    if (!$blocked) { throw 'Allowed non-tunnel route' }
}
$nic.HardwareInterface=$true
$blocked=$false
try { Select-GuardTunnel @($nic) @(23,23) | Out-Null } catch { $blocked=$true }
if (!$blocked) { throw 'Accepted physical NIC' }
$dir=Join-Path $env:TEMP ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    Set-Content "$dir\a.conf" -Encoding ASCII -Value "[Peer]`nEndpoint = 192.0.2.1:51820"
    if ((Find-GuardEndpoint '192.0.2.1' $dir) -ne '192.0.2.1:51820') { throw 'conf' }
    if (Find-GuardEndpoint '192.0.2.2' $dir) { throw 'wrong server' }
    Set-Content "$dir\b.vpn" -Encoding ASCII -Value 'vpn://AAAAMnicq1YqTi0pycxLL1ayUooOSE0tio3Jc81LKcjPzCtRsFUwtDTSM9Az0jO0MgGCmDylWgCwQQ-F'
    if (Find-GuardEndpoint '192.0.2.1' $dir) { throw 'ambiguous' }
    if ((Get-Endpoint '192.0.2.1:51820').ServerPort -ne 51820) { throw 'port' }
    foreach ($bad in '1.2.3.4:0','256.0.0.1:2','10.1.1.1:65536','example.org:443') {
        $blocked=$false
        try { Get-Endpoint $bad | Out-Null } catch { $blocked=$true }
        if (!$blocked) { throw 'invalid address accepted' }
    }
    . "$windows\Start.ps1"
    Copy-Tools "$dir\Installed tools"
    foreach ($name in 'Start.cmd','windows\TrafficControl\TrafficControl.ps1','linux\claude_reset.py','windows\VpnGuard\Restore.cmd','windows\VpnGuard\Endpoint.ps1','windows\ClaudeReset.ps1') {
        if (!(Test-Path -LiteralPath "$dir\Installed tools\$name")) { throw "Missing $name" }
    }
    $env:ProgramFiles=$dir
    Save-Recovery $false
    if ((Get-Content "$dir\ClaudeReset-VpnGuard\scope.txt") -ne 'Both') { throw 'Scope' }
    Save-Recovery $true
    if ((Get-Content "$dir\ClaudeReset-VpnGuard\scope.txt") -ne 'Windows') { throw 'Scope' }
    Write-Host 'PASS parser, endpoints, install and recovery files'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }
