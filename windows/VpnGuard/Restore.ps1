$ErrorActionPreference='Stop'
try {
    if ((Read-Host 'Remove VPN Guard and allow direct traffic? Type OFF') -cne 'OFF') { return }
    $scope=(Get-Content -LiteralPath "$PSScriptRoot\scope.txt" -Raw).Trim()
    if ($scope -notin 'Windows','Both') { throw 'Unknown scope' }
    & "$PSScriptRoot\Guard.ps1" Off -WindowsOnly:($scope -eq 'Windows')
} catch { Write-Host $_.Exception.Message; Read-Host 'Press Enter'; exit 1 }
Read-Host 'Press Enter'
