# Hydaelyn - download mount pictures from BG-Wiki for the hotbar and Mounts window.
# For your own use only. The pictures are Square Enix's; don't share or upload them.
#
# What it does:
#   1. Asks BG-Wiki for every page in Category:Mounts.
#   2. Gets the main picture of each page.
#   3. Crops it square, shrinks it to 80x80 and saves it as icons\custom\<Mount>.png
#
# Run it with get_mount_icons.bat, or in PowerShell:
#   .\get_mount_icons.ps1            (skips mounts that already have an icon)
#   .\get_mount_icons.ps1 -Force     (replaces them)
#   .\get_mount_icons.ps1 -KeepRaw   (also keeps the full-size pictures in tools\mount_images)

param(
    [switch]$Force,
    [switch]$KeepRaw,
    [int]$Size = 80
)

$ErrorActionPreference = 'Stop'
# Older Windows PowerShell only speaks old TLS by default. Turn on TLS 1.2, and 1.3 where Windows has it.
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 -bor [Net.SecurityProtocolType]'Tls13' }
catch { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 }
# If PowerShell still can't connect, we use curl.exe (built into Windows 10 and 11) instead.
$script:useCurl = $false
$curl = (Get-Command curl.exe -ErrorAction SilentlyContinue).Source
$ua = 'Hydaelyn-mount-icons/1.1 (personal use, one request per second)'
Add-Type -AssemblyName System.Drawing

$api     = 'https://www.bg-wiki.com/api.php'
$headers = @{ 'User-Agent' = $ua }
$here    = Split-Path -Parent $MyInvocation.MyCommand.Path
$outDir  = Join-Path (Split-Path -Parent $here) 'icons\custom'
$rawDir  = Join-Path $here 'mount_images'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ($KeepRaw) { New-Item -ItemType Directory -Force -Path $rawDir | Out-Null }

function Get-Url($url, $outFile) {
    if (-not $script:useCurl) {
        try {
            if ($outFile) { Invoke-WebRequest -Uri $url -Headers $headers -OutFile $outFile -UseBasicParsing; return }
            return (Invoke-WebRequest -Uri $url -Headers $headers -UseBasicParsing).Content
        } catch {
            if (-not $curl) { throw }
            Write-Host "PowerShell couldn't connect ($($_.Exception.Message)). Switching to curl.exe."
            $script:useCurl = $true
        }
    }
    if ($outFile) {
        & $curl -s -L -f -A $ua -o $outFile $url
        if ($LASTEXITCODE -ne 0) { throw "curl.exe failed ($LASTEXITCODE) on $url" }
        return
    }
    $tmpJson = [IO.Path]::GetTempFileName()
    & $curl -s -L -f -A $ua -o $tmpJson $url
    if ($LASTEXITCODE -ne 0) { Remove-Item $tmpJson -ErrorAction SilentlyContinue; throw "curl.exe failed ($LASTEXITCODE) on $url" }
    $text = [IO.File]::ReadAllText($tmpJson, [Text.Encoding]::UTF8)
    Remove-Item $tmpJson -ErrorAction SilentlyContinue
    return $text
}

function Ask($query) {
    Start-Sleep -Milliseconds 1000
    return (Get-Url "$api`?$query&format=json" $null) | ConvertFrom-Json
}

# 1. every page in the category
$titles = @()
$cont = ''
do {
    $r = Ask ("action=query&list=categorymembers&cmtitle=Category:Mounts&cmtype=page&cmlimit=500" + $cont)
    $titles += $r.query.categorymembers | ForEach-Object { $_.title }
    $cont = if ($r.continue.cmcontinue) { '&cmcontinue=' + [uri]::EscapeDataString($r.continue.cmcontinue) } else { '' }
} while ($cont)
Write-Host "Found $($titles.Count) mount pages."

function Save-Icon($srcFile, $dest) {
    $img = [System.Drawing.Image]::FromFile($srcFile)
    try {
        $side = [Math]::Min($img.Width, $img.Height)
        $sx = [int](($img.Width - $side) / 2)
        $sy = [int](($img.Height - $side) / 2)
        $bmp = New-Object System.Drawing.Bitmap $Size, $Size
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($img, (New-Object System.Drawing.Rectangle 0, 0, $Size, $Size),
                     (New-Object System.Drawing.Rectangle $sx, $sy, $side, $side),
                     [System.Drawing.GraphicsUnit]::Pixel)
        $g.Dispose()
        $bmp.Save($dest, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
    } finally { $img.Dispose() }
}

$saved = 0; $skipped = 0; $missing = @()
foreach ($title in $titles) {
    # "Raptor (Mount)" -> "Raptor"
    $name = ($title -replace '\s*\(.*\)\s*$', '').Trim()
    $bad = [IO.Path]::GetInvalidFileNameChars()
    foreach ($c in $bad) { $name = $name.Replace([string]$c, '') }
    $dest = Join-Path $outDir ($name + '.png')
    if ((Test-Path $dest) -and -not $Force) { $skipped++; continue }

    try {
        $t = [uri]::EscapeDataString($title)
        $url = $null
        # the page's main picture
        $r = Ask "action=query&titles=$t&prop=pageimages&piprop=original"
        foreach ($p in $r.query.pages.PSObject.Properties) {
            if ($p.Value.original.source) { $url = $p.Value.original.source }
        }
        # fallback: the first picture on the page
        if (-not $url) {
            $r = Ask "action=query&titles=$t&prop=images&imlimit=20"
            $file = $null
            foreach ($p in $r.query.pages.PSObject.Properties) {
                $file = $p.Value.images | Where-Object { $_.title -match '\.(png|jpg|jpeg|gif)$' } |
                        Select-Object -First 1 -ExpandProperty title
            }
            if ($file) {
                $r = Ask ("action=query&titles=" + [uri]::EscapeDataString($file) + "&prop=imageinfo&iiprop=url")
                foreach ($p in $r.query.pages.PSObject.Properties) { $url = $p.Value.imageinfo[0].url }
            }
        }
        if (-not $url) { $missing += $name; continue }

        $ext = [IO.Path]::GetExtension(($url -split '\?')[0])
        $tmp = if ($KeepRaw) { Join-Path $rawDir ($name + $ext) } else { [IO.Path]::GetTempFileName() + $ext }
        Start-Sleep -Milliseconds 1000
        Get-Url $url $tmp
        Save-Icon $tmp $dest
        if (-not $KeepRaw) { Remove-Item $tmp -ErrorAction SilentlyContinue }
        $saved++
        Write-Host "  $name"
    } catch {
        $missing += $name
        Write-Host "  $name - failed: $($_.Exception.Message)"
    }
}

Write-Host ""
Write-Host "Saved $saved, skipped $skipped (already there; use -Force to replace)."
if ($missing.Count) { Write-Host "No picture for: $($missing -join ', ')" }
Write-Host "Icons are in $outDir. In game: //hy reload"
