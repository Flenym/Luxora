# Windows / PowerShell 7. Isolated API for the registered Luxora HTTPS origin.
# This script never starts a public tunnel or replaces an existing listener.
[CmdletBinding()]
param([switch]$WithMedia)
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or $PSVersionTable.PSVersion.Major -lt 7) {
    throw 'Windows PowerShell 7 or later is required for per-user DPAPI storage.'
}
Set-Location (Split-Path -Parent $PSScriptRoot)
if (!(Test-Path services/api/dist/server.js)) { throw 'Build services/api first.' }
if (Get-NetTCPConnection -LocalPort 2222 -State Listen -ErrorAction SilentlyContinue) {
    throw 'Port 2222 is busy. The existing listener was left untouched.'
}
$state = Join-Path $env:LOCALAPPDATA 'Luxora/iphone-preview'
New-Item -ItemType Directory -Force -Path $state | Out-Null
$keyFile = Join-Path $state 'keys.dpapi'
if (-not (Test-Path $keyFile)) {
    if (Test-Path (Join-Path $state 'preview.db')) { throw 'Restore the original preview keys first.' }
    $keys = 1..2 | ForEach-Object {
        [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).TrimEnd('=').Replace('+','-').Replace('/','_')
    }
    $sealed = ConvertTo-SecureString ($keys -join ':') -AsPlainText -Force | ConvertFrom-SecureString
    New-Item -ItemType File -Path $keyFile -Value $sealed | Out-Null
}
$keys = ((Get-Content $keyFile -Raw | ConvertTo-SecureString) | ConvertFrom-SecureString -AsPlainText).Split(':')
if ($keys.Count -ne 2) { throw 'Invalid preview key file.' }
$process = [Diagnostics.ProcessStartInfo]::new((Get-Command node.exe).Source)
$process.UseShellExecute = $false
$process.CreateNoWindow = $true
$process.WorkingDirectory = (Get-Location).Path
$process.ArgumentList.Add('services/api/dist/server.js')
$process.Environment.Clear()
foreach ($key in 'SystemRoot','TEMP','TMP','PATH','USERPROFILE','LOCALAPPDATA') {
    $process.Environment[$key] = [Environment]::GetEnvironmentVariable($key)
}
$settings = @{
    NODE_ENV = 'production'
    HOST = '127.0.0.1'
    PORT = '2222'
    CORS_ORIGINS = 'https://luxora.cloudpub.ru'
    DATABASE_PATH = (Join-Path $state 'preview.db')
    STORAGE_LOCAL_PATH = (Join-Path $state 'blobs')
    UPLOAD_STAGING_PATH = (Join-Path $state 'uploads')
    JWT_SECRET = $keys[0]
    DATA_ENCRYPTION_KEYS = (@{preview = $keys[1]} | ConvertTo-Json -Compress)
    ACTIVE_DATA_ENCRYPTION_KEY_ID = 'preview'
    PHONE_AUTH_ENABLED = 'false'
}
if ($WithMedia) {
    if (!(Test-Path data/media.env) -or !(Test-Path data/qa/media-local.env)) {
        throw 'Missing managed LiveKit or local relay configuration. See infra/calls/README.md.'
    }
    $cloud = ConvertFrom-StringData (Get-Content data/media.env -Raw)
    $relay = ConvertFrom-StringData (Get-Content data/qa/media-local.env -Raw)
    if ($cloud.LIVEKIT_URL -notmatch '^wss://[a-zA-Z0-9-]+\.livekit\.cloud$') {
        throw 'A managed LiveKit origin is required for remote devices.'
    }
    if ((docker inspect -f '{{.State.Health.Status}}' luxora-calls-turn-1) -ne 'healthy') {
        throw 'Local TURN is not ready.'
    }
    $relayArgs = docker inspect -f '{{json .Config.Cmd}}' luxora-calls-turn-1 | ConvertFrom-Json
    if (!$relay.TURN_SHARED_SECRET -or $relayArgs -cnotcontains "--static-auth-secret=$($relay.TURN_SHARED_SECRET)") {
        throw 'Running TURN does not match the local configuration.'
    }
    $settings.CALLS_LIVEKIT_URL = $cloud.LIVEKIT_URL
    $settings.CALLS_LIVEKIT_API_KEY = $cloud.LIVEKIT_API_KEY
    $settings.CALLS_LIVEKIT_API_SECRET = $cloud.LIVEKIT_API_SECRET
    # The iOS SDK negotiates provider ICE via LiveKit. This auxiliary endpoint
    # is only reachable by clients on the development host.
    $settings.CALLS_TURN_SHARED_SECRET = $relay.TURN_SHARED_SECRET
    $settings.CALLS_TURN_URLS = 'turn:127.0.0.1:3478?transport=udp'
}
foreach ($entry in $settings.GetEnumerator()) { $process.Environment[$entry.Key] = $entry.Value }
$api = [Diagnostics.Process]::Start($process)
try {
    for ($i = 0; $i -lt 30; $i++) {
        if ($api.HasExited) { throw 'API startup failed.' }
        Start-Sleep -Seconds 1
        try { $caps = Invoke-RestMethod http://127.0.0.1:2222/v1/capabilities -TimeoutSec 2 }
        catch { continue }
        $listener = Get-NetTCPConnection -LocalPort 2222 -State Listen
        if ($listener.OwningProcess -ne $api.Id -or $listener.LocalAddress -ne '127.0.0.1' -or
            $caps.features.phoneAuthentication -ne $false -or $caps.features.passwordAuthentication -ne $true -or
            $caps.features.calls -ne $WithMedia.IsPresent) { throw 'Unexpected listener or capabilities.' }
        Write-Host "iPhone preview ready on loopback. PID $($api.Id)"
        return
    }
    throw 'API readiness timed out.'
} catch {
    if (!$api.HasExited) { $api.Kill() }
    throw
}
