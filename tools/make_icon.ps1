# Creates the placeholder icons as uncompressed 32-bit DDS files:
#  - icon_autoAnimalSales.dds      256x256 mod icon (mod list / ModHub)
#  - menuIcon_autoAnimalSales.dds  128x128 white glyph on transparent (in-game menu tab and page header)
# For a ModHub release, replace them with proper icons converted by the GIANTS Texture Tool.
param(
    [string]$ModDir = "$PSScriptRoot\..\FS25_AutoAnimalSales"
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function Write-Dds([System.Drawing.Bitmap]$bmp, [string]$path) {
    $w = $bmp.Width; $h = $bmp.Height
    $rect = New-Object System.Drawing.Rectangle 0, 0, $w, $h
    $data = $bmp.LockBits($rect, 'ReadOnly', ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb))
    $pixels = New-Object byte[] ($w * $h * 4)
    [System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $pixels, 0, $pixels.Length)
    $bmp.UnlockBits($data)

    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter $ms
    $bw.Write([uint32]0x20534444)          # "DDS "
    $bw.Write([uint32]124)                 # header size
    $bw.Write([uint32]0x0000100F)          # CAPS | HEIGHT | WIDTH | PITCH | PIXELFORMAT
    $bw.Write([uint32]$h)
    $bw.Write([uint32]$w)
    $bw.Write([uint32]($w * 4))            # pitch
    $bw.Write([uint32]0)                   # depth
    $bw.Write([uint32]0)                   # mipmap count
    for ($i = 0; $i -lt 11; $i++) { $bw.Write([uint32]0) }
    $bw.Write([uint32]32)                  # pixel format size
    $bw.Write([uint32]0x41)                # RGB | ALPHAPIXELS
    $bw.Write([uint32]0)                   # fourCC
    $bw.Write([uint32]32)                  # bit count
    $bw.Write([uint32]0x00FF0000)          # R mask
    $bw.Write([uint32]0x0000FF00)          # G mask
    $bw.Write([uint32]0x000000FF)          # B mask
    $bw.Write([uint32]4278190080)          # A mask (0xFF000000)
    $bw.Write([uint32]0x1000)              # caps: TEXTURE
    for ($i = 0; $i -lt 4; $i++) { $bw.Write([uint32]0) }
    $bw.Write($pixels)                     # GDI+ stores BGRA, matching the masks above
    $bw.Flush()

    $full = Join-Path (Resolve-Path -LiteralPath (Split-Path $path)).Path (Split-Path $path -Leaf)
    [System.IO.File]::WriteAllBytes($full, $ms.ToArray())
    Write-Host "Icon written: $full"
}

function New-Canvas([int]$size) {
    $bmp = New-Object System.Drawing.Bitmap $size, $size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.TextRenderingHint = 'AntiAliasGridFit'
    return $bmp, $g
}

$fmt = New-Object System.Drawing.StringFormat
$fmt.Alignment = 'Center'
$fmt.LineAlignment = 'Center'
$euro = [string][char]0x20AC

# --- mod icon ---
$size = 256
$bmp, $g = New-Canvas $size
$g.Clear([System.Drawing.Color]::FromArgb(255, 46, 94, 52))
$gold = [System.Drawing.Color]::FromArgb(255, 222, 184, 92)
$g.DrawRectangle((New-Object System.Drawing.Pen $gold, 10), 5, 5, $size - 10, $size - 10)
$g.DrawString("AUTO", (New-Object System.Drawing.Font "Arial", 40, ([System.Drawing.FontStyle]::Bold)), [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF 0, 30, $size, 60), $fmt)
$g.DrawString($euro, (New-Object System.Drawing.Font "Arial", 72, ([System.Drawing.FontStyle]::Bold)), (New-Object System.Drawing.SolidBrush $gold), (New-Object System.Drawing.RectangleF 0, 85, $size, 90), $fmt)
$g.DrawString("ANIMALS", (New-Object System.Drawing.Font "Arial", 30, ([System.Drawing.FontStyle]::Bold)), [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF 0, 175, $size, 50), $fmt)
$g.Dispose()
Write-Dds $bmp (Join-Path $ModDir "icon_autoAnimalSales.dds")
$bmp.Dispose()

# --- menu tab icon: white barn outline with euro sign, transparent background ---
$size = 128
$bmp, $g = New-Canvas $size
$g.Clear([System.Drawing.Color]::FromArgb(0, 255, 255, 255))
$pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 9
$pen.LineJoin = 'Round'
$barn = [System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF 16, 118),
    (New-Object System.Drawing.PointF 16, 52),
    (New-Object System.Drawing.PointF 64, 12),
    (New-Object System.Drawing.PointF 112, 52),
    (New-Object System.Drawing.PointF 112, 118)
)
$g.DrawLines($pen, $barn)
$g.DrawLine($pen, 12, 118, 116, 118)
$g.DrawString($euro, (New-Object System.Drawing.Font "Arial", 44, ([System.Drawing.FontStyle]::Bold)), [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF 0, 52, $size, 64), $fmt)
$g.Dispose()
Write-Dds $bmp (Join-Path $ModDir "menuIcon_autoAnimalSales.dds")
$bmp.Dispose()
