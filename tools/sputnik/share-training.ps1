$ErrorActionPreference = 'Stop'
$local = Join-Path $PSScriptRoot '.local'
$key = Join-Path $local 'sputnik-tunnl'
$knownHosts = Join-Path $local 'tunnl-known-hosts'
$domainFile = Join-Path $local 'training-domain.txt'
if (!(Test-Path -LiteralPath $key) -or !(Test-Path -LiteralPath $knownHosts)) {
    throw 'Нужно подключить ключ Спутника к tunnl.gg.'
}
$expected = if (Test-Path -LiteralPath $domainFile) { (Get-Content -LiteralPath $domainFile -Raw).Trim() }
$ssh = (Get-Command ssh.exe).Source
$sshArgs = @('-n','-T','-i',"`"$key`"",'-o','BatchMode=yes','-o','IdentitiesOnly=yes',
    '-o','StrictHostKeyChecking=yes','-o',"`"UserKnownHostsFile=$knownHosts`"",'-o','ConnectTimeout=12',
    '-o','ServerAliveInterval=20','-R','80:127.0.0.1:8766','stable@proxy.tunnl.gg','output=json')

$env:HF_HUB_OFFLINE = '1'
$env:PYTHONIOENCODING = 'utf-8'
$python = Join-Path $local 'python/python.exe'
$backendArgs = @('-u','lan.py','127.0.0.1/32','--port','8766','--train')
try {
    $launchLock = [IO.File]::Open((Join-Path $local 'share-launch.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
} catch [IO.IOException] {
    if (($_.Exception.HResult -band 0xffff) -in 32,33) { return }
    throw
}
$backend = $null
$tunnel = $null
try {
    $backend = Start-Process -FilePath $python -ArgumentList $backendArgs -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -RedirectStandardOutput "$local/training-out.log" -RedirectStandardError "$local/training-errors.log" -PassThru
    $deadline = (Get-Date).AddMinutes(8)
    do {
        if ($backend.HasExited) { throw (Get-Content "$local/training-errors.log" -Raw) }
        $ready = Select-String -LiteralPath "$local/training-out.log" -SimpleMatch 'training-invites.txt' -Quiet
        if (!$ready) { Start-Sleep -Seconds 1 }
    } until ($ready -or (Get-Date) -ge $deadline)
    if (!$ready) { throw 'Модель не успела загрузиться.' }

    while (!$backend.HasExited) {
        $tunnel = Start-Process -FilePath $ssh -ArgumentList $sshArgs -WindowStyle Hidden -RedirectStandardOutput "$local/tunnel-out.log" -RedirectStandardError "$local/tunnel-errors.log" -PassThru
        $deadline = (Get-Date).AddMinutes(1)
        do {
            $log = (Get-Content -LiteralPath "$local/tunnel-out.log" -Raw) + "`n" + (Get-Content -LiteralPath "$local/tunnel-errors.log" -Raw)
            $publicOrigin = [regex]::Match($log, 'https://[a-z0-9-]+\.tunnl\.gg').Value
            if (!$publicOrigin -and !$tunnel.HasExited) { Start-Sleep -Seconds 1 }
        } until ($publicOrigin -or $tunnel.HasExited -or (Get-Date) -ge $deadline)
        if (!$publicOrigin) {
            if ($log -match 'Stable URLs need this SSH key registered') {
                throw 'Аккаунт tunnl.gg должен подтвердить привязку ключа Спутника.'
            }
            if (!$expected) { throw 'tunnl.gg не выдал постоянный адрес. Проверь разовое подключение.' }
            if (!$tunnel.HasExited) { Stop-Process -Id $tunnel.Id }
            Start-Sleep -Seconds 5
            continue
        }
        if ($expected -and $expected -ne $publicOrigin) { throw 'Адрес изменился. Приглашения привязаны к прежнему адресу.' }
        $deadline = (Get-Date).AddMinutes(2)
        do {
            $health = & curl.exe -fs --max-time 8 "$publicOrigin/health"
            if ($health -ne 'Sputnik ready') { Start-Sleep -Seconds 2 }
        } until ($health -eq 'Sputnik ready' -or $tunnel.HasExited -or (Get-Date) -ge $deadline)
        if ($health -ne 'Sputnik ready') {
            if (!$expected) { throw 'Проверка внешнего адреса не прошла.' }
            if (!$tunnel.HasExited) { Stop-Process -Id $tunnel.Id }
            Start-Sleep -Seconds 5
            continue
        }
        $expected = $publicOrigin
        Set-Content -LiteralPath $domainFile -Value $publicOrigin

        foreach ($kind in @('links','author-link')) {
            $source = if ($kind -eq 'links') { 'training-invites.txt' } else { 'training-author-link.txt' }
            $links = @(Get-Content -LiteralPath "$local/$source" | Where-Object { $_ } | ForEach-Object {
                "$publicOrigin$(([uri]$_).AbsolutePath)"
            })
            [IO.File]::WriteAllLines("$local/training-public-$kind.txt", [string[]]$links)
        }
        Write-Output "Чат готов: $publicOrigin/chat/"
        while (!$backend.HasExited -and !$tunnel.HasExited) { Start-Sleep -Seconds 2 }
    }
} finally {
    if ($tunnel -and !$tunnel.HasExited) { Stop-Process -Id $tunnel.Id }
    if ($backend -and !$backend.HasExited) { Stop-Process -Id $backend.Id }
    $launchLock.Dispose()
}
