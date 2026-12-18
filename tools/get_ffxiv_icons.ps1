# Downloads FFXIV action icons from XIVAPI (v2.xivapi.com) for personal use.
# XIVAPI is a public FFXIV data API made for tools like this.
#
#   get_ffxiv_icons.bat                    every job, one folder per job
#   get_ffxiv_icons.bat -Jobs WHM,RDM      only these jobs
#   get_ffxiv_icons.bat -Flat              everything in one folder
#   get_ffxiv_icons.bat -LowRes            40x40 icons instead of 80x80
#   get_ffxiv_icons.bat -Removed           look up every name in removed_actions.txt
#   get_ffxiv_icons.bat -Names Stoneskin,Protect   look up these names
#
# Name lookups also find actions that were removed from the game, as long as
# their icons are still in the game files. They go in ffxiv_icons\Removed.
#
# Icons are saved as "<Action Name>.png" (e.g. "Fire III.png") so they can be
# copied straight into TabBar's icons\custom folder.

param(
    [string[]]$Jobs = @(),
    [string]$Out = (Join-Path $PSScriptRoot 'ffxiv_icons'),
    [switch]$Flat,
    [switch]$LowRes,
    [switch]$Removed,
    [string[]]$Names = @(),
    [string]$NamesFile = (Join-Path $PSScriptRoot 'removed_actions.txt'),
    [int]$DelayMs = 250
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$api = 'https://v2.xivapi.com/api'
$headers = @{ 'User-Agent' = 'TabBar-icon-fetch/2.0 (personal use)' }
$want = @($Jobs | ForEach-Object { $_ -split ',' } | Where-Object { $_ } | ForEach-Object { $_.Trim().ToUpper() })

New-Item -ItemType Directory -Force -Path $Out | Out-Null

# Name mode: look up specific action names (current or removed)
$lookup = @($Names | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($Removed -and (Test-Path -LiteralPath $NamesFile)) {
    $lookup += @(Get-Content -LiteralPath $NamesFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
}
if ($lookup.Count -gt 0) {
    $dir = Join-Path $Out 'Removed'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    # a known blank "no icon" file, to throw away blanks
    $blankHash = $null
    $blankFile = Join-Path $Out 'Role\Protect.png'
    if (Test-Path -LiteralPath $blankFile) { $blankHash = (Get-FileHash -Algorithm MD5 -LiteralPath $blankFile).Hash }
    $got = 0
    foreach ($n in ($lookup | Sort-Object -Unique)) {
        $safe = $n -replace '[\\/:*?"<>|]', ''
        $dest = Join-Path $dir "$safe.png"
        if (Test-Path -LiteralPath $dest) { continue }
        $q = 'Name="' + ($n -replace '"', '') + '"'
        $url = "$api/search?sheets=Action&limit=20&fields=Name,Icon,IsPvP&query=" + [uri]::EscapeDataString($q)
        try { $r = Invoke-RestMethod -Headers $headers -Uri $url } catch { Write-Warning "  $n lookup failed: $($_.Exception.Message)"; continue }
        Start-Sleep -Milliseconds $DelayMs
        $saved = $false
        # prefer non-PvP rows; try each until one has a real icon
        $rowsSorted = @($r.results | Sort-Object { [int][bool]$_.fields.IsPvP })
        foreach ($row in $rowsSorted) {
            $f = $row.fields
            if (-not $f.Icon) { continue }
            $path = if ($LowRes -or -not $f.Icon.path_hr1) { $f.Icon.path } else { $f.Icon.path_hr1 }
            try {
                Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri ("$api/asset?format=png&path=" + [uri]::EscapeDataString($path)) -OutFile $dest
            } catch { continue }
            Start-Sleep -Milliseconds $DelayMs
            if ($blankHash -and (Get-FileHash -Algorithm MD5 -LiteralPath $dest).Hash -eq $blankHash) {
                Remove-Item -LiteralPath $dest
                continue
            }
            $saved = $true
            break
        }
        if ($saved) { Write-Host "  $n"; $got++ } else { Write-Host "  $n - no icon found" -ForegroundColor DarkYellow }
    }
    Write-Host ""
    Write-Host "Done. $got icons in $dir" -ForegroundColor Green
    return
}

# 1. list every player action (not PvP) with its icon and job
Write-Host 'Getting the action list from XIVAPI...' -ForegroundColor Cyan
$actions = @()
$url = "$api/search?sheets=Action&limit=500&fields=Name,Icon,ClassJob.Abbreviation&query=" +
       [uri]::EscapeDataString('+IsPlayerAction=true -IsPvP=true')
while ($url) {
    try {
        $r = Invoke-RestMethod -Headers $headers -Uri $url
    } catch {
        Write-Warning "XIVAPI request failed: $($_.Exception.Message)"
        break
    }
    foreach ($row in $r.results) {
        $f = $row.fields
        if (-not $f.Name -or -not $f.Icon) { continue }
        $abbr = $null
        if ($f.ClassJob -and $f.ClassJob.fields) { $abbr = $f.ClassJob.fields.Abbreviation }
        if (-not $abbr) { $abbr = 'Role' }
        $path = if ($LowRes -or -not $f.Icon.path_hr1) { $f.Icon.path } else { $f.Icon.path_hr1 }
        $actions += [pscustomobject]@{ Name = $f.Name; Job = $abbr; Path = $path }
    }
    Write-Host "  $($actions.Count) actions so far"
    $url = if ($r.next) { "$api/search?limit=500&cursor=" + [uri]::EscapeDataString($r.next) } else { $null }
    Start-Sleep -Milliseconds $DelayMs
}

if ($want.Count -gt 0) {
    $actions = @($actions | Where-Object { $want -contains $_.Job.ToUpper() -or $_.Job -eq 'Role' })
}
Write-Host "$($actions.Count) actions to download" -ForegroundColor Cyan

# 2. download each icon as PNG
$total = 0
foreach ($a in $actions) {
    $name = $a.Name -replace '[\\/:*?"<>|]', ''
    $dir = if ($Flat) { $Out } else { Join-Path $Out $a.Job }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $dest = Join-Path $dir "$name.png"
    if (Test-Path -LiteralPath $dest) { continue }
    $iconUrl = "$api/asset?format=png&path=" + [uri]::EscapeDataString($a.Path)
    try {
        Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $iconUrl -OutFile $dest
        Write-Host "  $($a.Job)  $name"
        $total++
    } catch {
        Write-Warning "  $name failed: $($_.Exception.Message)"
    }
    Start-Sleep -Milliseconds $DelayMs
}

Write-Host ""
Write-Host "Done. $total new icons in $Out" -ForegroundColor Green
Write-Host "Copy the ones you want into TabBar\icons\custom, then //tb reload in game."
