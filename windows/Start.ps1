$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
function Copy-Tools([string]$dest) {
    $sourceRoot=Split-Path -Parent $PSScriptRoot

    foreach ($file in @('Start.cmd','README.md','linux/README.md','linux/claude-reset','linux/claude_reset.py',
        'windows/Start.ps1','windows/ClaudeReset.ps1','windows/README.md','windows/run.cmd','windows/audit.cmd',
        'windows/TrafficControl.cmd','windows/VpnGuard.cmd') +
        @(Get-ChildItem -LiteralPath "$PSScriptRoot\TrafficControl" -File -Filter '*.ps1' | ForEach-Object { "windows/TrafficControl/$($_.Name)" }) +
        @(Get-ChildItem -LiteralPath "$PSScriptRoot\VpnGuard" -File | Where-Object Extension -in '.ps1','.sh','.cmd','.md' | ForEach-Object { "windows/VpnGuard/$($_.Name)" })) {
        $target=Join-Path $dest $file
        New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
        Copy-Item -LiteralPath (Join-Path $sourceRoot $file) -Destination $target
    }
}
function Install-Tools {
    $base=Join-Path $env:LOCALAPPDATA 'ClaudeResetTools'
    $dest=Join-Path $base ([guid]::NewGuid().ToString('N'))
    Write-Host "Папка установки — $dest"
    if ((Read-Host 'Скопировать утилиты и создать ярлык в меню «Пуск»? [Y/N]') -ne 'Y') { return }
    Copy-Tools $dest
    $link=(New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) 'ClaudeReset Tools.lnk'))
    $link.TargetPath=Join-Path $dest 'Start.cmd'
    $link.WorkingDirectory=$dest
    $link.Save()
    Write-Host 'Готово. Запускайте ClaudeReset Tools из меню «Пуск». Настройки сети не изменялись.'
}
if ($MyInvocation.InvocationName -eq '.') { return }
while ($true) {
    Write-Host "`nClaudeReset Tools"
    Write-Host '1  Аудит Windows'
    Write-Host '2  Очистка Claude Desktop'
    Write-Host '3  Traffic Control'
    Write-Host '4  VPN Guard — установка, проверка и откат'
    Write-Host '5  Ubuntu / WSL — аудит и меню'
    Write-Host '6  Установить комплект для текущего пользователя'
    Write-Host '0  Выход'
    $action=Read-Host 'Выберите действие'
    if ($action -eq '0') { break }
    try {
        switch ($action) {
            '1' { & "$PSScriptRoot\audit.cmd" }
            '2' { & "$PSScriptRoot\run.cmd" }
            '3' { & "$PSScriptRoot\TrafficControl.cmd" }
            '4' { & "$PSScriptRoot\VpnGuard.cmd" }
            '5' {
                $path=wsl.exe -e wslpath -u "$root\linux\claude-reset"
                if ($LASTEXITCODE) { throw 'Проверьте дистрибутив WSL по умолчанию.' }
                $linuxAction=Read-Host '1 — аудит, 2 — меню, Enter — назад'
                if ($linuxAction -eq '1') { wsl.exe -e bash "$path" --audit }
                if ($linuxAction -eq '2') { wsl.exe -e bash "$path" }
            }
            '6' { Install-Tools }
        }
    } catch { Write-Host $_.Exception.Message -ForegroundColor Red }
}
