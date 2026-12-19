# Creates a simple placeholder mod icon (256x256, uncompressed 32-bit DDS).
# For a ModHub release, replace it with a proper icon converted by the GIANTS Texture Tool.
param(
    [string]$OutFile = "$PSScriptRoot\..\FS25_AutoAnimalSales\icon_autoAnimalSales.dds"
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$size = 256
$bmp = New-Object System.Drawing.Bitmap $size, $size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.TextRenderingHint = 'AntiAliasGridFit'

$g.Clear([System.Drawing.Color]::FromArgb(255, 46, 94, 52))
$border = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 222, 184, 92)), 10
$g.DrawRectangle($border, 5, 5, $size - 10, $size - 10)

$fmt = New-Object System.Drawing.StringFormat
$fmt.Alignment = 'Center'
$fmt.LineAlignment = 'Center'
$white = [System.Drawing.Brushes]::White
$gold = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 222, 184, 92))

$g.DrawString("AUTO", (New-Object System.Drawing.Font "Arial", 40, ([System.Drawing.FontStyle]::Bold)), $white, (New-Object System.Drawing.RectangleF 0, 30, $size, 60), $fmt)
$g.DrawString([string][char]0x20AC, (New-Object System.Drawing.Font "Arial", 72, ([System.Drawing.FontStyle]::Bold)), $gold, (New-Object System.Drawing.RectangleF 0, 85, $size, 90), $fmt)
$g.DrawString("ANIMALS", (New-Object System.Drawing.Font "Arial", 30, ([System.Drawing.FontStyle]::Bold)), $white, (New-Object System.Drawing.RectangleF 0, 175, $size, 50), $fmt)
$g.Dispose()

# --- write DDS (A8R8G8B8, no mipmaps) ---
$rect = New-Object System.Drawing.Rectangle 0, 0, $size, $size
$data = $bmp.LockBits($rect, 'ReadOnly', ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb))
$pixels = New-Object byte[] ($size * $size * 4)
[System.Runtime.InteropServices.Marshal]::Copy($data.Scan0, $pixels, 0, $pixels.Length)
$bmp.UnlockBits($data)
$bmp.Dispose()

$ms = New-Object System.IO.MemoryStream
$w = New-Object System.IO.BinaryWriter $ms
$w.Write([uint32]0x20534444)          # "DDS "
$w.Write([uint32]124)                 # header size
$w.Write([uint32]0x0000100F)          # CAPS | HEIGHT | WIDTH | PITCH | PIXELFORMAT
$w.Write([uint32]$size)               # height
$w.Write([uint32]$size)               # width
$w.Write([uint32]($size * 4))         # pitch
$w.Write([uint32]0)                   # depth
$w.Write([uint32]0)                   # mipmap count
for ($i = 0; $i -lt 11; $i++) { $w.Write([uint32]0) }
$w.Write([uint32]32)                  # pixel format size
$w.Write([uint32]0x41)                # RGB | ALPHAPIXELS
$w.Write([uint32]0)                   # fourCC
$w.Write([uint32]32)                  # bit count
$w.Write([uint32]0x00FF0000)          # R mask
$w.Write([uint32]0x0000FF00)          # G mask
$w.Write([uint32]0x000000FF)          # B mask
$w.Write([uint32]4278190080)          # A mask (0xFF000000)
$w.Write([uint32]0x1000)              # caps: TEXTURE
$w.Write([uint32]0); $w.Write([uint32]0); $w.Write([uint32]0); $w.Write([uint32]0)
$w.Write($pixels)                     # GDI+ stores BGRA, matching the masks above
$w.Flush()

[System.IO.File]::WriteAllBytes((Resolve-Path -LiteralPath (Split-Path $OutFile)).Path + "\" + (Split-Path $OutFile -Leaf), $ms.ToArray())
Write-Host "Icon written: $OutFile"
