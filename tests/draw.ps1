# Draws the layout written by run.py. Approximate: fonts and button art differ in game.
param([string]$Layout,[string]$Png)
Add-Type -AssemblyName System.Drawing
$bmp=New-Object Drawing.Bitmap 1000,700
$g=[Drawing.Graphics]::FromImage($bmp);$g.TextRenderingHint='AntiAliasGridFit';$g.Clear([Drawing.Color]::FromArgb(70,85,70))
function C($r,$v,$b,$a=1) {[Drawing.Color]::FromArgb([int](255*[Math]::Min(1,[double]$a)),[int](255*[double]$r),[int](255*[double]$v),[int](255*[double]$b))}
foreach ($line in [IO.File]::ReadAllLines($Layout)) {
    $p=$line.Split("`t")
    $x,$y,$w,$h=[single]$p[1],[single]$p[2],[single]$p[3],[single]$p[4]
    $g.ResetClip()
    if ($p[9]) {$c=$p[9].Split(',');$g.SetClip((New-Object Drawing.RectangleF $c[0],$c[1],$c[2],$c[3]))}
    if ($p[0] -eq 'rect') {$g.FillRectangle((New-Object Drawing.SolidBrush (C $p[5] $p[6] $p[7] $p[8])),$x,$y,$w,$h);continue}
    if ($p[0] -eq 'dot') {$g.SmoothingMode='AntiAlias';$g.FillEllipse((New-Object Drawing.SolidBrush (C $p[5] $p[6] $p[7] $p[8])),$x,$y,$w,$h);$g.SmoothingMode='Default';continue}
    if ($p[0] -eq 'line') {$g.SmoothingMode='AntiAlias';$g.DrawLine((New-Object Drawing.Pen (C $p[5] $p[6] $p[7] $p[8]),2),$x,$y,$w,$h);continue}
    $size=if ($p[12] -eq 'XL') {22} elseif ($p[12] -eq 'L') {16} elseif ($p[12] -eq 'S') {10} else {12}
    $font=New-Object Drawing.Font 'Arial',$size,([Drawing.FontStyle]::Regular),([Drawing.GraphicsUnit]::Pixel)
    $f=New-Object Drawing.StringFormat ([Drawing.StringFormat]::GenericTypographic);$f.FormatFlags=$f.FormatFlags -bor 'MeasureTrailingSpaces'
    $str=($p[13..($p.Length-1)] -join ' ') -replace '\|H.*?\|h(.*?)\|h','$1'
    # Split into colored runs, then flow word by word.
    $runs=@();$ink=C $p[5] $p[6] $p[7]
    foreach ($m in [regex]::Matches($str,'\|c([0-9a-f]{8})|\|r|[^|]+|\|')) {
        if ($m.Groups[1].Success) {$ink=[Drawing.ColorTranslator]::FromHtml('#'+$m.Groups[1].Value.Substring(2))}
        elseif ($m.Value -eq '|r') {$ink=C $p[5] $p[6] $p[7]}
        else {foreach ($q in [regex]::Matches($m.Value,'\S+\s*|\s+')) {$runs+=,@($q.Value,$ink)}}
    }
    $total=0;foreach ($r in $runs) {$total+=$g.MeasureString($r[0],$font,9999,$f).Width}
    $cx=$x;$cy=$y
    if ($p[10] -eq 'CENTER') {$cx=$x+[Math]::Max(0,($w-$total)/2);if ($h -gt 16) {$cy=$y+($h-$size)/2-1}} elseif ($p[10] -eq 'RIGHT') {$cx=$x+$w-$total}
    foreach ($r in $runs) {
        $rw=$g.MeasureString($r[0],$font,9999,$f).Width
        if ($cx+$rw -gt $x+$w+6) {if ($p[11] -eq '1') {$cx=$x;$cy+=13} elseif ($p[10] -eq 'LEFT') {$g.DrawString([string][char]0x2026,$font,(New-Object Drawing.SolidBrush $r[1]),$cx,$cy,$f);break}}
        $g.DrawString($r[0],$font,(New-Object Drawing.SolidBrush $r[1]),$cx,$cy,$f);$cx+=$rw
    }
}
$bmp.Save($Png)
