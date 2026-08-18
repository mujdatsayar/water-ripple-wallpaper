<#
  Water Ripple - wallpaper embedding tool
  ------------------------------------------------------------------
  Embeds an image into bg.js as a base64 data URL.
  Why this is needed: Lively opens the wallpaper over file://, and WebGL
  cannot load a file:// image into a texture (CORS). A data URL counts as
  same-origin, so it works cleanly.

  Usage:
    .\set-wallpaper.ps1                      -> embeds the current Windows wallpaper
    .\set-wallpaper.ps1 -Path "C:\photo.jpg" -> embeds the given image
    .\set-wallpaper.ps1 -Clear               -> removes the embedded image
#>
[CmdletBinding()]
param(
    [string] $Path,
    [switch] $Clear,
    [int]    $MaxWidth = 3840
)

$ErrorActionPreference = 'Stop'
$here  = Split-Path -Parent $MyInvocation.MyCommand.Path
$bgJs  = Join-Path $here 'bg.js'

if ($Clear) {
    Set-Content -Path $bgJs -Value 'window.BG_DATA = "";' -Encoding UTF8
    Write-Host "Embedded wallpaper removed. The built-in gradient will be used." -ForegroundColor Green
    exit 0
}

if (-not $Path) {
    $Path = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name WallPaper).WallPaper
    if (-not $Path -or -not (Test-Path $Path)) {
        Write-Error "Could not find the current Windows wallpaper. Pass a file with -Path."
    }
    Write-Host "Using the current Windows wallpaper:" -ForegroundColor Cyan
    Write-Host "  $Path"
}

if (-not (Test-Path $Path)) { Write-Error "File not found: $Path" }

Add-Type -AssemblyName System.Drawing

$img = [System.Drawing.Image]::FromFile((Resolve-Path $Path))
try {
    $w = $img.Width; $h = $img.Height
    Write-Host "Source: ${w}x${h}"

    # Downscale very large images so the base64 payload stays reasonable
    if ($w -gt $MaxWidth) {
        $nw = $MaxWidth
        $nh = [int][math]::Round($h * ($MaxWidth / $w))
        $bmp = New-Object System.Drawing.Bitmap $nw, $nh
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($img, 0, 0, $nw, $nh)
        $g.Dispose()
        Write-Host "Resized to: ${nw}x${nh}"
    } else {
        $bmp = New-Object System.Drawing.Bitmap $img
    }

    # Encode as JPEG at quality 88
    $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() |
             Where-Object { $_.MimeType -eq 'image/jpeg' }
    $prm = New-Object System.Drawing.Imaging.EncoderParameters 1
    $prm.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter(
        [System.Drawing.Imaging.Encoder]::Quality, [int64]88)

    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, $codec, $prm)
    $bytes = $ms.ToArray()
    $ms.Dispose(); $bmp.Dispose()
}
finally { $img.Dispose() }

$b64 = [Convert]::ToBase64String($bytes)
$mb  = [math]::Round($b64.Length / 1MB, 2)

$content = @"
/* Generated automatically by set-wallpaper.ps1
   Source: $Path
   Date:   $(Get-Date -Format 'yyyy-MM-dd HH:mm') */
window.BG_DATA = "data:image/jpeg;base64,$b64";
"@

Set-Content -Path $bgJs -Value $content -Encoding UTF8

Write-Host ""
Write-Host "bg.js written ($mb MB)." -ForegroundColor Green
Write-Host "Reload the wallpaper in Lively (or restart Lively)."
