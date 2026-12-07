param([switch]$Check, [string]$TestChannel, [string]$InstallChannel, [switch]$CheckUpdates)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Join-Path $env:LOCALAPPDATA 'LarpDeck'
if ($Check) { $root = Join-Path $env:TEMP ('LarpDeck-test-' + [guid]::NewGuid()) }
$config = Join-Path $root 'settings.json'
$sources = [ordered]@{
    AMD = @('larpcity/larp', '-windows-amd-FULL\.zip$')
    NVIDIA = @('larpcity/larp', '-windows(?:-nvidia)?-FULL\.zip$')
    'AMD comunitario' = @('iceboerg00/larp-amd', '^larp-amd-(?:fix-)?[0-9]+(?:\.[0-9]+)+\.zip$')
}
$headers = @{ 'User-Agent' = 'LarpDeck' }
$launcherVersion = [version]'0.1.4'
$projectUrl = 'https://github.com/filipe131115/larp-deck'

function Find-Release($channel, [hashtable]$catalog) {
    $repo, $pattern = $sources[$channel]
    $releases = if ($catalog) { $catalog[$repo] } else {
        Invoke-RestMethod "https://api.github.com/repos/$repo/releases?per_page=20" -Headers $headers -TimeoutSec 15
    }
    foreach ($release in $releases) {
        if ($release.draft -or $release.tag_name -notmatch '^(?:v[0-9][\w.-]*|amd-[0-9]+(?:\.[0-9]+)+)$') { continue }
        foreach ($asset in $release.assets) {
            if ($asset.name -match $pattern -and $asset.digest -match '^sha256:([0-9a-f]{64})$') {
                return @{ Tag = $release.tag_name; Url = $asset.browser_download_url; Sha = $Matches[1]; Name = $asset.name }
            }
        }
    }
    throw "Pacote completo com SHA-256 indisponivel para $channel."
}
function Get-UpdateCatalog {
    $launcherTag = $null
    try {
        $latest = Invoke-RestMethod 'https://api.github.com/repos/filipe131115/larp-deck/releases/latest' -Headers $headers -TimeoutSec 12
        if ($latest.tag_name -match '^v?(\d+\.\d+\.\d+)$') { $launcherTag = $Matches[1] }
    } catch { }
    $catalog = @{}
    foreach ($repo in ($sources.Values | ForEach-Object { $_[0] } | Select-Object -Unique)) {
        try {
            $catalog[$repo] = Invoke-RestMethod "https://api.github.com/repos/$repo/releases?per_page=20" -Headers $headers -TimeoutSec 12
        } catch { $catalog[$repo] = $null }
    }
    $runners = @{}
    foreach ($channel in $sources.Keys) {
        try { $runners[$channel] = (Find-Release $channel $catalog).Tag } catch { $runners[$channel] = $null }
    }
    [pscustomobject]@{ Launcher = $launcherTag; Runners = $runners }
}
function Find-Runner($path) {
    foreach ($dir in @((Join-Path $path 'Larp'), $path)) {
        if ((Test-Path -LiteralPath (Join-Path $dir 'bin\larp.exe') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $dir 'bin\launch.ps1') -PathType Leaf)) { return $dir }
    }
}
function Get-Runner($channel) {
    $base = Join-Path $root $channel
    if (!(Test-Path -LiteralPath $base)) { return }
    foreach ($folder in (Get-ChildItem -LiteralPath $base -Directory |
        Where-Object Name -Match '^(?:v[0-9][\w.-]*|amd-[0-9]+(?:\.[0-9]+)+)$' | Sort-Object CreationTimeUtc -Descending)) {
        $runner = Find-Runner $folder.FullName
        if ($runner) { return $runner }
    }
}
function Get-RunnerTag([string]$channel) {
    $runner = Get-Runner $channel
    if (!$runner) { return }
    $tag = Split-Path $runner -Leaf
    if ($tag -eq 'Larp') { return (Split-Path (Split-Path $runner -Parent) -Leaf) }
    return $tag
}
function Install-Runner($channel, $release) {
    $base = Join-Path $root $channel
    $target = Join-Path $base $release.Tag
    $runner = Find-Runner $target
    if ($runner) { return $runner }
    if (Test-Path -LiteralPath $target) { throw "Pasta incompleta: $target" }
    $previous = Get-Runner $channel
    $stage = Join-Path $base ('.download-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    try {
        $archive = Join-Path $stage 'package.zip'
        $unpacked = Join-Path $stage 'unpacked'
        $url = [uri]$release.Url
        if ($url.Scheme -ne 'https' -or $url.Host -ne 'github.com') { throw 'Origem de download inesperada.' }
        Invoke-WebRequest -Uri $url -Headers $headers -OutFile $archive -UseBasicParsing -TimeoutSec 180
        $sha = [Security.Cryptography.SHA256]::Create()
        $stream = [IO.File]::OpenRead($archive)
        try { $packageHash = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') }
        finally { $stream.Dispose(); $sha.Dispose() }
        if ($packageHash -ne $release.Sha) { throw 'O SHA-256 do pacote nao confere.' }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($archive, $unpacked)
        $runner = Find-Runner $unpacked
        if (!$runner) { throw 'O pacote nao contem os arquivos do runner.' }
        if ($previous) {
            $data = Join-Path $previous 'data'
            $destination = Join-Path $runner 'data'
            if (Test-Path -LiteralPath $data) {
                if (Test-Path -LiteralPath $destination) { throw 'O pacote ja possui uma pasta data. O save anterior foi preservado.' }
                Copy-Item -LiteralPath $data -Destination $destination -Recurse
            }
        }
        Move-Item -LiteralPath $unpacked -Destination $target
        return (Find-Runner $target)
    } finally {
        $fullStage = [IO.Path]::GetFullPath($stage)
        if ([IO.Path]::GetDirectoryName($fullStage) -eq [IO.Path]::GetFullPath($base) -and
            (Split-Path $fullStage -Leaf) -match '^\.download-[a-f0-9-]{36}$') {
            Remove-Item -LiteralPath $fullStage -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
if ($CheckUpdates) {
    Get-UpdateCatalog
    return
}
if (!$InstallChannel) {
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
    $auto = if ($gpus -match 'NVIDIA') { 'NVIDIA' } elseif ($gpus -match 'AMD|Radeon') { 'AMD' }
}
if ($Check) {
    "GPU: $($gpus -join ', '); Auto: $auto"
    foreach ($channel in $sources.Keys) {
        $release = Find-Release $channel
        "$channel | $($release.Tag) | $($release.Name)"
        if ($channel -eq $TestChannel) { Install-Runner $channel $release }
    }
    return
}

if ($InstallChannel) {
    if (!$sources.Contains($InstallChannel)) { throw 'Versao do Larp invalida.' }
    $release = Find-Release $InstallChannel
    [pscustomobject]@{ Runner = Install-Runner $InstallChannel $release; Version = $release.Tag }
    return
}

. (Join-Path $PSScriptRoot 'LarpDeck.UI.ps1')
