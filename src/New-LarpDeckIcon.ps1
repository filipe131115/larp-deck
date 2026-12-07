param([Parameter(Mandatory)][string]$OutputFolder)
Add-Type -AssemblyName System.Drawing

$images = foreach ($size in 16, 24, 32, 48, 64, 128, 256) {
    $bitmap = [Drawing.Bitmap]::new($size, $size)
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = 'AntiAlias'
    $graphics.ScaleTransform($size / 100, $size / 100)
    $tile = [Drawing.Drawing2D.GraphicsPath]::new()
    $tile.AddArc(2, 2, 31, 31, 180, 90)
    $tile.AddArc(67, 2, 31, 31, 270, 90)
    $tile.AddArc(67, 67, 31, 31, 0, 90)
    $tile.AddArc(2, 67, 31, 31, 90, 90)
    $tile.CloseFigure()
    $tileInk = [Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml('#1F132E'))
    $edge = [Drawing.Pen]::new([Drawing.ColorTranslator]::FromHtml('#875178'), 3)
    $sunset = [Drawing.Drawing2D.LinearGradientBrush]::new(
        [Drawing.Point]::new(48, 23), [Drawing.Point]::new(60, 79),
        [Drawing.ColorTranslator]::FromHtml('#FFE0A8'), [Drawing.ColorTranslator]::FromHtml('#EF64C5')
    )
    $v = [Drawing.Point[]]@(
        [Drawing.Point]::new(16, 27), [Drawing.Point]::new(29, 27),
        [Drawing.Point]::new(42, 57), [Drawing.Point]::new(55, 27),
        [Drawing.Point]::new(68, 27), [Drawing.Point]::new(48, 72),
        [Drawing.Point]::new(36, 72)
    )
    $graphics.FillPath($tileInk, $tile)
    $graphics.DrawPath($edge, $tile)
    $graphics.FillPolygon($sunset, $v)
    $graphics.FillRectangle($sunset, 73, 27, 12, 45)
    if ($size -ge 24) {
        $graphics.FillRectangle($sunset, 25, 79, 19, 3)
        $graphics.FillRectangle($sunset, 51, 79, 29, 3)
    }
    $stream = [IO.MemoryStream]::new()
    $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
    [pscustomobject]@{ Size = $size; Data = $stream.ToArray() }
    $stream.Dispose()
    $sunset.Dispose()
    $edge.Dispose()
    $tileInk.Dispose()
    $tile.Dispose()
    $graphics.Dispose()
    $bitmap.Dispose()
}
[IO.File]::WriteAllBytes((Join-Path $OutputFolder 'larp-deck-mark.png'), $images[-1].Data)
$writer = [IO.BinaryWriter]::new([IO.File]::Create((Join-Path $OutputFolder 'larp-deck-vice.ico')))
try {
    $writer.Write([uint16]0)
    $writer.Write([uint16]1)
    $writer.Write([uint16]$images.Count)
    $offset = 6 + 16 * $images.Count
    foreach ($entry in $images) {
        $dimension = [byte]($entry.Size % 256)
        $writer.Write($dimension)
        $writer.Write($dimension)
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$entry.Data.Length)
        $writer.Write([uint32]$offset)
        $offset += $entry.Data.Length
    }
    foreach ($entry in $images) { $writer.Write([byte[]]$entry.Data) }
} finally { $writer.Dispose() }
