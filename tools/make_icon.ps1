# Creates the icons (barn, pig, bundle of bank notes) as DDS files:
#  - icon_autoAnimalSales.dds      512x512 colour mod icon (mod list / ModHub), BC1 without mipmaps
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

# --- menu tab icon: white glyph on transparent background ---
$bmp, $g = New-Canvas 128
$g.Clear([System.Drawing.Color]::FromArgb(0, 255, 255, 255))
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
Save-Icon $bmp "menuIcon_autoAnimalSales"
Save-Preview $bmp @(128, 48, 32) "menuIcon_preview.png"
$bmp.Dispose()

# --- mod icon: the same scene in colour, 512x512, BC1 without mipmaps (ModHub guidelines) ---
function Color([int]$r, [int]$gr, [int]$b) { [System.Drawing.Color]::FromArgb(255, $r, $gr, $b) }
function Brush($c) { New-Object System.Drawing.SolidBrush $c }
function Outline($c, [float]$w) { $p = New-Object System.Drawing.Pen $c, $w; $p.LineJoin = 'Round'; $p }
# outline only around the outside of a (possibly overlapping) shape: thick pen first, fill on top
function Fill-Outlined($g, $path, $fill, $line, [float]$w) {
    $g.DrawPath((Outline $line $w), $path)
    $g.FillPath((Brush $fill), $path)
}

$bmp, $g = New-Canvas 512
$g.ScaleTransform(4, 4)

# sky and meadow
$sky = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.PointF 0, 0), (New-Object System.Drawing.PointF 0, 104), (Color 92 160 222), (Color 196 226 246)
$g.FillRectangle($sky, 0, 0, 128, 104)
$meadow = New-Object System.Drawing.Drawing2D.LinearGradientBrush (New-Object System.Drawing.PointF 0, 100), (New-Object System.Drawing.PointF 0, 128), (Color 110 170 70), (Color 62 120 44)
$g.FillRectangle($meadow, 0, 100, 128, 28)

# barn: red walls, dark roof, white trim, big door with cross bracing
$dark = Color 52 40 38
$white = Color 245 242 235
$barnBody = New-Object System.Drawing.Drawing2D.GraphicsPath
$barnBody.AddPolygon((New-Points @(16, 108, 16, 56, 28, 27, 64, 10, 100, 27, 112, 56, 112, 108)))
$g.FillPath((Brush (Color 176 42 36)), $barnBody)
$roof = Outline $dark 7
$roof.StartCap = 'Round'; $roof.EndCap = 'Round'
$g.DrawLines($roof, (New-Points @(11, 60, 25, 25, 64, 6, 103, 25, 117, 60)))
$trim = Outline $white 2.5
$g.DrawLines($trim, (New-Points @(16, 108, 16, 60)))
$g.DrawLines($trim, (New-Points @(112, 108, 112, 60)))
$g.FillRectangle((Brush $dark), 55, 29, 18, 15)          # hayloft door
$g.DrawRectangle($trim, 55, 29, 18, 15)
$g.FillRectangle((Brush (Color 130 28 24)), 44, 64, 40, 44)   # main door
$g.DrawRectangle($trim, 44, 64, 40, 44)
$g.DrawLine($trim, 44, 64, 84, 108); $g.DrawLine($trim, 84, 64, 44, 108)
$g.DrawLine($trim, 64, 64, 64, 108)

# shadows on the meadow
$shadow = Brush ([System.Drawing.Color]::FromArgb(70, 20, 50, 10))
$g.FillEllipse($shadow, 18, 114, 60, 10)
$g.FillEllipse($shadow, 78, 116, 44, 9)

# pig
$pink = Color 244 172 178
$pinkDark = Color 176 92 104
Fill-Outlined $g (New-PigPath) $pink $pinkDark 3
$tailPen = Outline $pinkDark 3
$tailPen.StartCap = 'Round'; $tailPen.EndCap = 'Round'
$g.DrawArc($tailPen, $tailArc[0], $tailArc[1], $tailArc[2], $tailArc[3], $tailArc[4], $tailArc[5])
$g.FillEllipse((Brush (Color 232 150 158)), 85, 74, 10, 13)   # snout front
$g.FillEllipse((Brush $pinkDark), 87, 77, 2.5, 3.5)            # nostrils
$g.FillEllipse((Brush $pinkDark), 91, 77, 2.5, 3.5)
$g.FillEllipse((Brush $dark), 74.5, 73.5, 5, 5)                 # eye
$g.FillEllipse((Brush $white), 76.5, 74.5, 1.6, 1.6)
$g.FillPolygon((Brush (Color 226 140 150)), (New-Points @(67, 68, 69.5, 58, 76, 66)))   # inner ear

# bundle of bank notes with a paper band
$green = Color 120 178 96
$greenDark = Color 46 96 50
foreach ($n in $notes) { Fill-Outlined $g (New-NotePath $n) $green $greenDark 2.5 }
$g.FillPath((Brush $greenDark), (New-RingPath))
$g.FillRectangle((Brush (Color 236 222 170)), 106, 103, 6, 20)   # band
$g.DrawRectangle((Outline (Color 150 130 80) 1), 106, 103, 6, 20)
$g.Dispose()
Save-Icon $bmp "icon_autoAnimalSales" -ToolArgs @("-format", "bc1", "-numMipmaps", "0") -Opaque
Save-Preview $bmp @(512, 128, 64) "modIcon_preview.png"
$bmp.Dispose()
