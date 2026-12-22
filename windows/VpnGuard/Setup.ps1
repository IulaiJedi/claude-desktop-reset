param([switch]$Elevated)
$ErrorActionPreference='Stop'
 . "$PSScriptRoot\Endpoint.ps1"
function Save-Recovery([bool]$WindowsOnly) {
    $dir=Join-Path $env:ProgramFiles 'ClaudeReset-VpnGuard'
    if (!(Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir | Out-Null
    }
    if ((Get-Item -LiteralPath $dir).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid recovery path' }
    foreach ($name in 'Restore.cmd','Restore.ps1','Guard.ps1','guard.sh','Tunnel.ps1') {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $dir -Force
    }
    $scope=if ($WindowsOnly) { 'Windows' } else { 'Both' }
    Set-Content -LiteralPath "$dir\scope.txt" -Value $scope -Encoding Ascii
    Write-Host "Откат без сети и без исходного архива — $dir\Restore.cmd"
}
function Get-Endpoint([string]$value) {
    if ($value.Trim() -notmatch '^((?:[0-9]{1,3}\.){3}[0-9]{1,3}):([1-9][0-9]{0,4})$') {
        throw 'Введите только IPv4 и порт через двоеточие.'
    }
    $address=$Matches[1]
    $port=[int]$Matches[2]
    $ip=$null
    if (![ipaddress]::TryParse($address,[ref]$ip) -or $ip.IPAddressToString -ne $address -or $port -gt 65535) {
        throw 'Проверьте адрес и порт сервера.'
    }
    return @{ServerAddress=$ip; ServerPort=$port}
}
function Test-Https([bool]$WindowsOnly) {
    $request=@('--noproxy','*','-4','--fail','--silent','--connect-timeout','5','--max-time','10','https://example.com/')
    & "$env:SystemRoot\System32\curl.exe" @request | Out-Null
    if ($LASTEXITCODE) { throw 'Нет доступа к example.com из Windows.' }
    if (!$WindowsOnly) {
        wsl.exe -d Ubuntu-24.04 -e /usr/bin/curl @request | Out-Null
        if ($LASTEXITCODE) { throw 'Нет доступа к example.com из Ubuntu. Проверьте curl и DNS.' }
    }
}
function Install-Protection([bool]$WindowsOnly) {
    $guard=Join-Path $PSScriptRoot 'Guard.ps1'
    if (Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object Group -eq 'Teamlead-Amnezia-Guard-v1') {
        throw 'Правила уже установлены. Проверьте состояние или снимите защиту перед переустановкой.'
    }
    $server=& $guard Check -WindowsOnly:$WindowsOnly -PassThru
    $transport=Read-Host 'Транспорт сервера: Enter = UDP (WireGuard, AmneziaWG), TCP = TCP-туннель'
    if (!$transport) { $transport='UDP' }
    if ($transport -notin 'UDP','TCP') { throw 'Нужен один транспорт UDP или TCP.' }
    $value=$null
    if ($transport -eq 'UDP' -and (Read-Host 'Найти Endpoint в файлах .vpn и .conf папки Downloads локально? [Y/N]') -eq 'Y') {
        $value=Find-GuardEndpoint $server (Join-Path $env:USERPROFILE 'Downloads')
    }
    if (!$value) {
        Write-Host 'Укажите путь к одному файлу .vpn или .conf либо введите IPv4:порт. Ключи и полный конфиг не вставляйте.'
        $value=(Read-Host 'Файл или Endpoint').Trim().Trim('"')
        if (!$value) { return }
        if ($value -match '^[A-Za-z]:\\.*\.(conf|vpn)$') {
            $found=@(Read-GuardEndpoints (Get-Item -LiteralPath $value) | Where-Object { $_.StartsWith($server+':') } | Sort-Object -Unique)
            if ($found.Count -ne 1) { throw 'Не удалось однозначно определить Endpoint для активного маршрута.' }
            $value=$found[0]
        }
    }
    $endpoint=Get-Endpoint $value
    if ($endpoint.ServerAddress.IPAddressToString -ne $server) { throw 'Адрес сервера не совпал с активным маршрутом.' }
    Write-Host "Сверьте с настройками вашего клиента — $value"
    Write-Host 'Без VPN интернет будет заблокирован даже после перезагрузки. Возможна потеря локальной сети и удалённого доступа.'
    Write-Host 'Установка проверит HTTPS через example.com до и после включения. При ошибке второй проверки защита будет снята.'
    if ((Read-Host 'Для установки на этом ПК введите ON') -cne 'ON') { return }
    Test-Https $WindowsOnly
    Save-Recovery $WindowsOnly
    & $guard On -WindowsOnly:$WindowsOnly -Transport $transport @endpoint
    try {
        Start-Sleep -Seconds 2
        Test-Https $WindowsOnly
    } catch {
        Write-Warning $_.Exception.Message
        Write-Warning 'Снимаю установленную защиту. После отката возможен прямой доступ в интернет.'
        & $guard Off -WindowsOnly:$WindowsOnly
        throw 'Установка отменена. Защита снята.'
    }
    Write-Host 'Установлено. Автозапуск включён. Проверьте обрыв по инструкции.' -ForegroundColor Green
}
if ($MyInvocation.InvocationName -eq '.') { return }
$admin=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    if ($Elevated) { throw 'Требуются права администратора.' }
    $argsList='-NoProfile -ExecutionPolicy Bypass -File "'+$PSCommandPath+'" -Elevated'
    $proc=Start-Process -FilePath "$PSHOME\powershell.exe" -ArgumentList $argsList -Verb RunAs -Wait -PassThru
    exit $proc.ExitCode
}
Set-Location -LiteralPath "$env:SystemRoot\System32"
while ($true) {
    Write-Host "`nVPN Guard | Windows 11 | WireGuard, AmneziaWG, TUN"
    Write-Host '1  Проверить совместимость без установки'
    Write-Host '2  Установить защиту'
    Write-Host '3  Показать состояние'
    Write-Host '4  Снять защиту'
    Write-Host '0  Выход'
    $action=Read-Host 'Выберите действие'
    if ($action -eq '0') { break }
    if ($action -notin '1','2','3','4') { continue }
    Write-Host '1  Только Windows (защита WSL не проверяется)'
    Write-Host '2  Windows и Ubuntu-24.04 в WSL2 mirrored'
    $scope=Read-Host 'Выберите системы или нажмите Enter для отмены'
    if ($scope -notin '1','2') { continue }
    $win=$scope -eq '1'
    try {
        switch ($action) {
            '1' { & "$PSScriptRoot\Guard.ps1" Check -WindowsOnly:$win }
            '2' { Install-Protection $win }
            '3' { & "$PSScriptRoot\Guard.ps1" Status -WindowsOnly:$win }
            '4' {
                if ((Read-Host 'Прямой доступ в интернет может восстановиться. Для снятия введите OFF') -ceq 'OFF') {
                    & "$PSScriptRoot\Guard.ps1" Off -WindowsOnly:$win
                }
            }
        }
    } catch { Write-Host $_.Exception.Message -ForegroundColor Red }
}
