# Creates the placeholder icons as uncompressed 32-bit DDS files:
#  - icon_autoAnimalSales.dds      256x256 mod icon (mod list / ModHub)
#  - menuIcon_autoAnimalSales.dds  128x128 white glyph on transparent (in-game menu tab and page header)
# For a ModHub release, replace them with proper icons converted by the GIANTS Texture Tool.
param(
    [string]$ModDir = "$PSScriptRoot\..\FS25_AutoAnimalSales",
    [string]$PreviewDir = ""   # optional: writes menuIcon_preview.png there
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

# --- menu tab icon: white barn with a pig and a bundle of bank notes in front, transparent background ---
function Add-Ellipse($path, [float]$x, [float]$y, [float]$w, [float]$h) { $path.AddEllipse($x, $y, $w, $h) }
function Add-RoundRect($path, [float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $d = 2 * $r
    $path.StartFigure()
    $path.AddArc($x, $y, $d, $d, 180, 90)
    $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
}
# Draws a filled white shape with a transparent gap around it, so it stands out in front of the barn lines.
function Draw-Foreground($g, $path, [float]$gap) {
    $clear = [System.Drawing.Color]::FromArgb(0, 0, 0, 0)
    $g.CompositingMode = 'SourceCopy'
    $halo = New-Object System.Drawing.Pen $clear, (2 * $gap)
    $halo.LineJoin = 'Round'
    $g.DrawPath($halo, $path)
    $g.FillPath((New-Object System.Drawing.SolidBrush $clear), $path)
    $g.CompositingMode = 'SourceOver'
    $g.FillPath([System.Drawing.Brushes]::White, $path)
}
function Cut-Out($g, $path) {
    $g.CompositingMode = 'SourceCopy'
    $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(0, 0, 0, 0))), $path)
    $g.CompositingMode = 'SourceOver'
}

$size = 128
$bmp, $g = New-Canvas $size
$g.Clear([System.Drawing.Color]::FromArgb(0, 255, 255, 255))

# barn: gambrel roof, walls, hayloft door
$pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 8
$pen.LineJoin = 'Round'
$pen.StartCap = 'Round'; $pen.EndCap = 'Round'
$barn = [System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF 14, 122),
    (New-Object System.Drawing.PointF 14, 56),
    (New-Object System.Drawing.PointF 26, 26),
    (New-Object System.Drawing.PointF 64, 8),
    (New-Object System.Drawing.PointF 102, 26),
    (New-Object System.Drawing.PointF 114, 56),
    (New-Object System.Drawing.PointF 114, 122)
)
$g.DrawLines($pen, $barn)
$g.FillRectangle([System.Drawing.Brushes]::White, 55, 28, 18, 16)

# pig, side view facing right
$pig = New-Object System.Drawing.Drawing2D.GraphicsPath
$pig.FillMode = 'Winding'
Add-Ellipse $pig 20 70 58 38                       # body
Add-Ellipse $pig 60 64 30 30                       # head
Add-RoundRect $pig 84 73 12 15 4                   # snout
$pig.AddPolygon([System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF 64, 70),
    (New-Object System.Drawing.PointF 69, 54),
    (New-Object System.Drawing.PointF 79, 67)))     # ear
Add-RoundRect $pig 27 98 11 22 3                   # rear leg
Add-RoundRect $pig 58 98 11 22 3                   # front leg
Draw-Foreground $g $pig 5
$tail = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 4
$tail.StartCap = 'Round'; $tail.EndCap = 'Round'
$g.DrawArc($tail, 21, 66, 10, 10, 90, 280)            # curly tail on the rump

$eye = New-Object System.Drawing.Drawing2D.GraphicsPath
Add-Ellipse $eye 74 73 6 6
Cut-Out $g $eye

# bundle of bank notes in front of the right wall: three staggered notes, the front one with a ring
$noteW = 38; $noteH = 20
foreach ($n in @(@(88, 89, 5), @(84, 96, 3), @(80, 103, 3))) {
    $note = New-Object System.Drawing.Drawing2D.GraphicsPath
    Add-RoundRect $note $n[0] $n[1] $noteW $noteH 3
    Draw-Foreground $g $note $n[2]
}
$ring = New-Object System.Drawing.Drawing2D.GraphicsPath
$ring.FillMode = 'Alternate'
Add-Ellipse $ring 92 106 14 14
Add-Ellipse $ring 96 110 6 6
Cut-Out $g $ring
$g.Dispose()
Write-Dds $bmp (Join-Path $ModDir "menuIcon_autoAnimalSales.dds")

# preview on a dark background at full and tab size
if ($PreviewDir) {
    $prev = New-Object System.Drawing.Bitmap 300, 150
    $pg = [System.Drawing.Graphics]::FromImage($prev)
    $pg.InterpolationMode = 'HighQualityBicubic'
    $pg.Clear([System.Drawing.Color]::FromArgb(255, 40, 44, 48))
    $pg.DrawImage($bmp, 10, 11, 128, 128)
    $pg.DrawImage($bmp, 170, 51, 48, 48)
    $pg.DrawImage($bmp, 240, 59, 32, 32)
    $pg.Dispose()
    $prev.Save((Join-Path $PreviewDir "menuIcon_preview.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $prev.Dispose()
}
$bmp.Dispose()
