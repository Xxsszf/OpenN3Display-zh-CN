
$ErrorActionPreference = 'Stop'
$gen = Get-Content -LiteralPath '.\src\make_ui_font.ps1' -Raw
$gen = $gen.Substring($gen.IndexOf('Add-Type -AssemblyName'))
$start = $gen.IndexOf('$en =')
$end = $gen.IndexOf('# The sizes')
$config = @(
  '$Out = ".\src\n3_ui_zh_font.h"'
  '$face = New-Object Windows.Media.GlyphTypeface ([Uri](Resolve-Path -LiteralPath ".\NotoSansSC.ttf").Path)'
  '$faces = @{Medium = $face; Bold = $face}'
)
$gen = $gen.Substring(0,$start) + (($config + '') -join [Environment]::NewLine) + $gen.Substring($end)
$gen = $gen -replace '(?m)^\$chars = .*$', '$chars = @(foreach ($c in (Get-Content -LiteralPath ".\glyphs.txt" -Raw -Encoding utf8).ToCharArray()) { [int]$c })'
$gen = $gen.Replace('$g = $face.CharacterToGlyphMap[$c]', 'if (!$face.CharacterToGlyphMap.ContainsKey($c)) { throw "Missing glyph $c" }; $g = $face.CharacterToGlyphMap[$c]')
$gen = $gen.Replace('@(''Medium'', 30), @(''Medium'', 36), @(''Medium'', 39), @(''Bold'', 39), @(''Bold'', 51)', '@(''Medium'', 27), @(''Medium'', 32), @(''Medium'', 35), @(''Bold'', 35), @(''Bold'', 45)')
$start = $gen.IndexOf('[void]$text.Append(@"')
$end = $gen.IndexOf('[void]$text.Append($tables', $start)
$head = @(
  '[void]$text.AppendLine("/* Noto Sans SC glyph subset. SIL OFL 1.1, see LICENSE-NotoSansSC.txt. */")'
  '[void]$text.AppendLine(("static const uint16_t ui_zh_chars[] = {{ {0} }};" -f ($chars -join ", ")))'
  '[void]$text.AppendLine(("static const ui_glyph ui_zh_font[5][{0}] = {{" -f $chars.Count))'
)
$gen = $gen.Substring(0,$start) + (($head + '') -join [Environment]::NewLine) + $gen.Substring($end)
$gen = $gen.Replace('uint32_t ui_font_bits','uint32_t ui_zh_bits').Replace('};`n#endif`n','};`n')
Invoke-Expression $gen

