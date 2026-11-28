Add-Type -AssemblyName System.IO.Compression.FileSystem
function Deps($a){ $z=[IO.Compression.ZipFile]::OpenRead($a); $e=$z.Entries | ? { $_.FullName -eq 'BUNDLE-METADATA/com.android.tools.build.libraries/dependencies.pb' }; $s=$e.Open(); $ms=New-Object IO.MemoryStream; $s.CopyTo($ms); $s.Close(); $z.Dispose()
  $t=[Text.Encoding]::ASCII.GetString($ms.ToArray()); $m=[regex]::Matches($t,'[a-zA-Z0-9_.\-]{3,}'); $out=@(); for($i=0;$i -lt $m.Count-2;$i++){ if($m[$i].Value -match '^[a-z][a-z0-9_]*(\.[a-z0-9_]+)+$' -and $m[$i+2].Value -match '^\d+(\.\d+)+'){ $out += "$($m[$i].Value):$($m[$i+1].Value):$($m[$i+2].Value)" } }; $out | sort -Unique }
$a = Deps 'C:\work\sweet-play-candidate-100\out\candy-house-v1.0.0-play-candidate-unsigned.aab'
$b = Deps 'C:\work\sweet-play-candidate-101\out\candy-house-v1.0.1-play-candidate-unsigned.aab'
"deps 43=" + $a.Count + " 44=" + $b.Count
Compare-Object $a $b | % { $_.SideIndicator + " " + $_.InputObject }
"--- ads in 44: " + (($b | ? { $_ -match 'ads|ump' }) -join ' ')
