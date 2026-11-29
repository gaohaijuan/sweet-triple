$ProgressPreference="SilentlyContinue"
$ErrorActionPreference = 'Continue'
$K=@('-i','C:/Users/Administrator/.ssh/orca_claude_251','-P','2222','-o','BatchMode=yes')
$R='C:\work\sweet-triple'; $Godot='C:\work\sweet-triple-launch\engine\Godot_v4.7.2-stable_win64_console.exe'
$S="C:/Users/Administrator/orca/projects/打砖块/tools/toolchain/android-sdk"; $BT="$S/build-tools/36.1.0"
$env:JAVA_HOME='C:\work\android\jdk\jdk-17.0.21+9'; $env:PATH="$env:JAVA_HOME\bin;$env:PATH"
$apk='C:\work\sweet-play-qa-104\out\candy-house-v1.0.4-qa.apk'
"apk " + (Get-Item $apk).Length + " " + (Get-FileHash $apk).Hash
"--- signature"; & "$BT\apksigner.bat" verify --print-certs $apk 2>&1 | ? { $_ -match 'Signer #1 certificate (DN|SHA-256)|Verifies|ERROR|WARNING: ' } | select -First 6
& "$BT\apksigner.bat" verify -v $apk 2>&1 | ? { $_ -match 'Verified using' }
"--- badging"; & "$BT\aapt2.exe" dump badging $apk 2>&1 | ? { $_ -match "^package:|^application-label:|^sdkVersion|^targetSdkVersion|^uses-permission|^launchable-activity|^native-code|debuggable" } | % { $_.Trim() }
"--- app id meta-data"; & "$BT\aapt2.exe" dump xmltree --file AndroidManifest.xml $apk 2>&1 | Select-String -Pattern 'APPLICATION_ID' -Context 0,1 | % { ($_.Line.Trim() + ' ' + ($_.Context.PostContext -join ' ').Trim()) }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$X = "C:\work\claude\qa101_x"; Remove-Item -Recurse -Force $X -EA 0; New-Item -ItemType Directory -Force $X | Out-Null
$z = [IO.Compression.ZipFile]::OpenRead($apk)
foreach($ent in $z.Entries){ if($ent.FullName -match '^assets/(.+)$' -and $ent.Name -ne ''){ $dst = Join-Path $X ($Matches[1] -replace '/','\'); New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null; [IO.Compression.ZipFileExtensions]::ExtractToFile($ent, $dst, $true) } }
"--- dex markers"
$dexes = $z.Entries | ? { $_.FullName -match '\.dex$' }
foreach($m in 'com/gameanalytics','com/google/android/ump','com/google/android/libraries/ads/mobile/sdk','com/android/billingclient','AndroidRuntimePlugin','com/candyhouse/bridge/CandyBridge','com/candyhouse/bridge/CandyAds','com/google/android/gms/ads/rewarded/RewardedAd','PoingGodotAdMob'){
  $hit = 0; foreach($d in $dexes){ $s = $d.Open(); $ms = New-Object IO.MemoryStream; $s.CopyTo($ms); $s.Close(); $t = [Text.Encoding]::ASCII.GetString($ms.ToArray()); if($t.Contains($m)){ $hit++ } }
  "$m in $hit dex"
}
$z.Dispose()
"extracted files: " + (Get-ChildItem $X -Recurse -File | measure).Count
scp @K dev@192.168.1.251:/tmp/sweetwin/sp/ageprobe.gd "$X/ageprobe.gd" | Out-Null
New-Item -ItemType Directory -Force "$X\tests" | Out-Null
foreach($t in 'age_gate_tests.gd','first_run_tests.gd','game_hud_tests.gd','number_text_tests.gd','analytics_tests.gd','eligibility_tests.gd','gma_backend_tests.gd'){ Copy-Item "$R\tests\$t" "$X\tests\$t" -Force }
$Q='C:/work/claude/qa-apk101'; Remove-Item -Recurse -Force $Q -EA 0; New-Item -ItemType Directory -Force "$Q/ump","$Q/first","$Q/hud" | Out-Null
function T($name, [string[]]$extra) {
  $p = Start-Process -FilePath $Godot -ArgumentList (@('--headless','--path',$X,'--script',"res://$name") + $extra) -PassThru -NoNewWindow -RedirectStandardOutput "$Q/o.txt" -RedirectStandardError "$Q/e.txt"; $null = $p.Handle
  if(-not $p.WaitForExit(600000)){ Stop-Process -Id $p.Id -Force; "$name TIMEOUT"; return }
  "$name exit=$($p.ExitCode) " + ((Get-Content "$Q/o.txt" | ? { $_ -match 'PROBE|checks' } | % { if($_.Length -gt 200){ $_.Substring(0,200) } else { $_ } }) -join ' ')
  Get-Content "$Q/e.txt" | ? { $_ -match 'SCRIPT ERROR|Parse Error' } | select -First 4
}
T 'ageprobe.gd' @()
New-Item -ItemType Directory -Force "$Q/age" | Out-Null
T 'tests/age_gate_tests.gd' @('--',"--qa-root=$Q/age")
T 'tests/first_run_tests.gd' @('--',"--qa-root=$Q/first")
T 'tests/game_hud_tests.gd' @('--',"--qa-root=$Q/hud")
New-Item -ItemType Directory -Force "$Q/num" | Out-Null
T "tests/number_text_tests.gd" @("--","--qa-root=$Q/num")
New-Item -ItemType Directory -Force "$Q/stats" | Out-Null
T "tests/analytics_tests.gd" @("--","--qa-root=$Q/stats")
T "tests/eligibility_tests.gd" @()
T "tests/gma_backend_tests.gd" @()
Remove-Item -Recurse -Force "$X\tests"
"QA APK VERIFY DONE"
