# Creates the icons (barn, pig, bundle of bank notes) as DDS files:
#  - icon_autoAnimalSales.dds      512x512 mod icon (mod list / ModHub): GIANTS ModHub background + glyph + title, BC1 without mipmaps
#  - menuIcon_autoAnimalSales.dds  128x128 white glyph on transparent (in-game menu tab and page header)
# The icons are drawn as PNG and converted by the GIANTS Texture Tool (menu icon: BC7 with mipmaps).
# Without the tool, uncompressed 32-bit DDS files are written instead.
param(
    [string]$ModDir = "$PSScriptRoot\..\FS25_AutoAnimalSales",
    [string]$PreviewDir = "",   # optional: writes menuIcon_preview.png and modIcon_preview.png there
    [string]$TextureTool = "C:\Program Files\GIANTS Software\GIANTS_Editor_10.0.14\tools\textureTool.exe"
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

# Converts the bitmap with the GIANTS Texture Tool, or writes it uncompressed if the tool is missing.
function Save-Icon([System.Drawing.Bitmap]$bmp, [string]$name, [string[]]$ToolArgs = @(), [switch]$Opaque) {
    $target = Join-Path (Resolve-Path -LiteralPath $ModDir).Path "$name.dds"
    if (-not (Test-Path -LiteralPath $TextureTool)) {
        Write-Warning "GIANTS Texture Tool not found ($TextureTool), writing uncompressed DDS."
        Write-Dds $bmp $target
        return
    }
    $work = Join-Path ([System.IO.Path]::GetTempPath()) ("aas_icons_" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $work | Out-Null
    try {
        $png = Join-Path $work "$name.png"
        if ($Opaque) {
            # 24-bit PNG, so the tool does not warn about a trivial alpha channel
            $rgb = $bmp.Clone((New-Object System.Drawing.Rectangle 0, 0, $bmp.Width, $bmp.Height), ([System.Drawing.Imaging.PixelFormat]::Format24bppRgb))
            $rgb.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
            $rgb.Dispose()
        } else {
            $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
        }
        # -inputs instead of a bare file name: the bare form (drag and drop) shows a confirmation dialog
        $out = & $TextureTool -silent -disableCacheServer -ignoreHash @ToolArgs -inputs $png 2>&1
        $dds = Join-Path $work "$name.dds"
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $dds)) { throw "Texture Tool failed for $name`: $out" }
        Move-Item -LiteralPath $dds $target -Force
        Write-Host "Icon written (Texture Tool): $target"
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}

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

function Save-Preview([System.Drawing.Bitmap]$bmp, [int[]]$sizes, [string]$name) {
    if (-not $PreviewDir) { return }
    $w = 20; foreach ($s in $sizes) { $w += $s + 20 }
    $h = $sizes[0] + 20
    $prev = New-Object System.Drawing.Bitmap $w, $h
    $pg = [System.Drawing.Graphics]::FromImage($prev)
    $pg.InterpolationMode = 'HighQualityBicubic'
    $pg.Clear([System.Drawing.Color]::FromArgb(255, 40, 44, 48))
    $x = 10
    foreach ($s in $sizes) { $pg.DrawImage($bmp, $x, [int](($h - $s) / 2), $s, $s); $x += $s + 20 }
    $pg.Dispose()
    $prev.Save((Join-Path $PreviewDir $name), [System.Drawing.Imaging.ImageFormat]::Png)
    $prev.Dispose()
}

# --- shared shapes, in a 128x128 coordinate space ---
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

function New-Points([float[]]$xy) {
    $pts = New-Object System.Drawing.PointF[] ($xy.Length / 2)
    for ($i = 0; $i -lt $pts.Length; $i++) { $pts[$i] = New-Object System.Drawing.PointF $xy[2 * $i], $xy[2 * $i + 1] }
    return , $pts
}
# barn outline with gambrel roof: wall bottom left .. wall bottom right
$barnPoints = New-Points @(14, 122, 14, 56, 26, 26, 64, 8, 102, 26, 114, 56, 114, 122)

# pig, side view facing right
function New-PigPath {
    $pig = New-Object System.Drawing.Drawing2D.GraphicsPath
    $pig.FillMode = 'Winding'
    Add-Ellipse $pig 20 70 58 38                       # body
    Add-Ellipse $pig 60 64 30 30                       # head
    Add-RoundRect $pig 84 73 12 15 4                   # snout
    $pig.AddPolygon((New-Points @(64, 70, 69, 54, 79, 67)))   # ear
    Add-RoundRect $pig 27 98 11 22 3                   # rear leg
    Add-RoundRect $pig 58 98 11 22 3                   # front leg
    return $pig
}
$tailArc = @(21, 66, 10, 10, 90, 280)                  # curly tail on the rump: x, y, w, h, start, sweep
$eyeRect = @(74, 73, 6, 6)

# bundle of bank notes: three staggered notes (x, y, gap in the menu icon), the front one with a ring
$noteW = 38; $noteH = 20
$notes = @(@(88, 89, 5), @(84, 96, 3), @(80, 103, 3))
function New-NotePath($n) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    Add-RoundRect $p $n[0] $n[1] $noteW $noteH 3
    return $p
}
function New-RingPath {
    $ring = New-Object System.Drawing.Drawing2D.GraphicsPath
    $ring.FillMode = 'Alternate'
    Add-Ellipse $ring 92 106 14 14
    Add-Ellipse $ring 96 110 6 6
    return $ring
}


# --- white glyph (barn, pig, bank notes) on transparent background, drawn in 128 units and scaled to $size ---
function New-GlyphBitmap([int]$size) {
    $bmp, $g = New-Canvas $size
    $g.Clear([System.Drawing.Color]::FromArgb(0, 255, 255, 255))
    $g.ScaleTransform($size / 128, $size / 128)
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 8
    $pen.LineJoin = 'Round'
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
    $g.DrawLines($pen, $barnPoints)
    $g.FillRectangle([System.Drawing.Brushes]::White, 55, 28, 18, 16)   # hayloft door

    Draw-Foreground $g (New-PigPath) 5
    $tail = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), 4
    $tail.StartCap = 'Round'; $tail.EndCap = 'Round'
    $g.DrawArc($tail, $tailArc[0], $tailArc[1], $tailArc[2], $tailArc[3], $tailArc[4], $tailArc[5])
    $eye = New-Object System.Drawing.Drawing2D.GraphicsPath
    Add-Ellipse $eye $eyeRect[0] $eyeRect[1] $eyeRect[2] $eyeRect[3]
    Cut-Out $g $eye

    foreach ($n in $notes) { Draw-Foreground $g (New-NotePath $n) $n[2] }
    Cut-Out $g (New-RingPath)
    $g.Dispose()
    return $bmp
}

# --- menu tab icon: the glyph at 128x128 ---
$bmp = New-GlyphBitmap 128
Save-Icon $bmp "menuIcon_autoAnimalSales"
Save-Preview $bmp @(128, 48, 32) "menuIcon_preview.png"
$bmp.Dispose()

# --- mod icon: GIANTS ModHub background, glyph and title, 512x512, BC1 without mipmaps (ModHub guidelines) ---
$background = Join-Path $PSScriptRoot "FS25_ModHub_BG512.png"
$bmp, $g = New-Canvas 512
$bg = [System.Drawing.Image]::FromFile((Resolve-Path -LiteralPath $background).Path)
$g.DrawImage($bg, 0, 0, 512, 512)
$bg.Dispose()

$glyphSize = 300
$glyph = New-GlyphBitmap $glyphSize
$g.DrawImage($glyph, [int]((512 - $glyphSize) / 2), 48, $glyphSize, $glyphSize)
$glyph.Dispose()

$title = "AUTO ANIMAL SALES"
$fmt = New-Object System.Drawing.StringFormat
$fmt.Alignment = 'Center'
$fmt.LineAlignment = 'Center'
$fontSize = 64
do {   # shrink the font until the title fits with a margin
    $font = New-Object System.Drawing.Font "Bahnschrift SemiBold Condensed", $fontSize, ([System.Drawing.FontStyle]::Regular), ([System.Drawing.GraphicsUnit]::Pixel)
    $width = $g.MeasureString($title, $font).Width
    $fontSize -= 2
} while ($width -gt 460)
$g.TextRenderingHint = 'AntiAlias'
$g.DrawString($title, $font, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF 0, 370, 512, 90), $fmt)
$g.Dispose()
Save-Icon $bmp "icon_autoAnimalSales" -ToolArgs @("-format", "bc1", "-numMipmaps", "0") -Opaque
Save-Preview $bmp @(512, 128, 64) "modIcon_preview.png"
$bmp.Dispose()
