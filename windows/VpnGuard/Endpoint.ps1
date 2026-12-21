# Accept only literal IPv4 endpoints. Never print configuration contents.
function Read-GuardEndpoints([IO.FileInfo]$File) {
    if ($File.Length -gt 1MB -or $File.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
    try {
        $raw=[IO.File]::ReadAllText($File.FullName).Trim()
        if ($raw.StartsWith('vpn://')) {
            $b64=$raw.Substring(6).Replace('-','+').Replace('_','/')
            $bytes=[Convert]::FromBase64String($b64.PadRight([int]([math]::Ceiling($b64.Length/4)*4),'='))
            if ($bytes.Length -lt 12 -or $bytes[4] -ne 120) { return }
            # Qt qCompress writes a big-endian size followed by zlib data.
            $stream=[IO.MemoryStream]::new($bytes,6,($bytes.Length-10),$false)
            $zip=[IO.Compression.DeflateStream]::new($stream,[IO.Compression.CompressionMode]::Decompress)
            try {
                $buffer=[byte[]]::new(1MB)
                $used=0
                while ($used -lt $buffer.Length) {
                    $n=$zip.Read($buffer,$used,($buffer.Length-$used))
                    if (!$n) { break }
                    $used+=$n
                }
                if ($used -eq $buffer.Length) { return }
                $raw=[Text.Encoding]::UTF8.GetString($buffer,0,$used)
            } finally { $zip.Dispose(); $stream.Dispose() }
        }
        foreach ($m in [regex]::Matches($raw,'(?im)(?:^|\\n)[ \t]*Endpoint[ \t]*=[ \t]*((?:[0-9]{1,3}\.){3}[0-9]{1,3}:[1-9][0-9]{0,4})(?=[\s\\"]|$)')) {
            $m.Groups[1].Value
        }
    } catch { return }
}
function Find-GuardEndpoint([string]$Server,[string]$Folder) {
    $values=@(Get-ChildItem -LiteralPath $Folder -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in '.vpn','.conf' } |
        ForEach-Object { Read-GuardEndpoints $_ } |
        Where-Object { $_.StartsWith($Server+':') } | Sort-Object -Unique)
    if ($values.Count -eq 1) { return $values[0] }
}
