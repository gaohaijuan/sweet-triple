$ProgressPreference="SilentlyContinue"
$ErrorActionPreference = 'Continue'
$K=@('-i','C:/Users/Administrator/.ssh/orca_claude_251','-P','2222','-o','BatchMode=yes')
$R='C:\work\sweet-triple'; $V='1.0.1'; $C="C:\work\sweet-play-candidate-104"; $O="$C\out"
$Godot='C:\work\sweet-triple-launch\engine\Godot_v4.7.2-stable_win64_console.exe'
$aab = "$O\candy-house-v$V-play-candidate-unsigned.aab"
$J='C:\work\android\jdk\jdk-17.0.21+9\bin\java.exe'; $BT='C:\work\sweet-play-internal-052\bundletool-all-1.18.3.jar'
"aab " + (Get-Item $aab).Length + " " + (Get-FileHash $aab).Hash
& $J -jar $BT validate --bundle $aab 2>&1 | select -Last 3
& $J -jar $BT dump manifest --bundle $aab 2>&1 | Out-File -Encoding utf8 "$C\manifest.xml"
"--- manifest"; Select-String -Path "$C\manifest.xml" -Pattern 'package=|versionCode|versionName|APPLICATION_ID|minSdk|targetSdk|gameanalytics|debuggable' | % { $_.Line.Trim() } | select -First 20
"--- start-up components (providers, initializers) in the manifest"
Select-String -Path "$C\manifest.xml" -Pattern '<provider|androidx.startup|Initializer|MobileAdsInitProvider|ads.mobile.sdk|com.google.android.ump|ADSERVICES|AD_ID' | % { $_.Line.Trim() }
"--- manifest vs 43 (1.0.0)"; Compare-Object (Get-Content 'C:\work\sweet-play-candidate-100\manifest.xml') (Get-Content "$C\manifest.xml") | % { $_.SideIndicator + " " + $_.InputObject.Trim() }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$sha = [Security.Cryptography.SHA256]::Create()
function Entries($a){ $h=@{}; $zz=[IO.Compression.ZipFile]::OpenRead($a); foreach($e in $zz.Entries){ if($e.Name -eq ''){continue}; $s=$e.Open(); $h[$e.FullName]=(($sha.ComputeHash($s) | % { $_.ToString('X2') }) -join '').Substring(0,16); $s.Close() }; $zz.Dispose(); $h }
$old = Entries 'C:\work\sweet-play-candidate-100\out\candy-house-v1.0.0-play-candidate-unsigned.aab'; $new = Entries $aab
"--- every bundle entry vs 43: entries 43=" + $old.Count + " 44=" + $new.Count
foreach($k in ($new.Keys | sort)){ if(-not $old.ContainsKey($k)){ "ADDED $k" } elseif($old[$k] -ne $new[$k]){ "CHANGED $k" } }
foreach($k in ($old.Keys | sort)){ if(-not $new.ContainsKey($k)){ "REMOVED $k" } }
$z = [IO.Compression.ZipFile]::OpenRead($aab)
"--- dex markers"
$dexes = $z.Entries | ? { $_.FullName -match '\.dex$' }
foreach($m in 'com/gameanalytics','com/google/android/ump','com/google/android/libraries/ads/mobile/sdk','com/android/billingclient','PoingGodotAdMob','com/candyhouse/bridge/CandyBridge','com/candyhouse/bridge/CandyAds','com/google/android/gms/ads/rewarded/RewardedAd'){
  $hit = 0; foreach($d in $dexes){ $s = $d.Open(); $ms = New-Object IO.MemoryStream; $s.CopyTo($ms); $s.Close(); $t = [Text.Encoding]::ASCII.GetString($ms.ToArray()); if($t.Contains($m)){ $hit++ } }
  "$m in $hit dex"
}
"--- GameAnalytics in the bundle"
foreach($e in ($z.Entries | ? { $_.FullName -match 'GameAnalytics|gameanalytics' -and $_.FullName -notmatch '\.(gdc|remap|gd)$' } | select -First 12)){ "{0} {1}" -f $e.FullName,$e.Length }
$aj = $z.Entries | ? { $_.FullName -match '/assets/data/analytics.json$' } | select -First 1
if($aj){ $rd = New-Object IO.StreamReader($aj.Open()); $kj = $rd.ReadToEnd() | ConvertFrom-Json; $rd.Close(); "analytics.json in bundle: game_key len=" + ([string]$kj.game_key).Length + " secret_key len=" + ([string]$kj.secret_key).Length; Remove-Variable kj } else { "analytics.json MISSING" }
"gradle cache gameanalytics-android versions: " + ((Get-ChildItem "$env:USERPROFILE\.gradle\caches\modules-2iles-2.1\com.gameanalytics.sdk\gameanalytics-android" -Directory -EA 0 | % Name) -join ',')
"--- data files in bundle vs repo"
foreach($f in 'levels.json','economy.json','ads_store.json','store.json','build.json','legal.json','house.json'){
  $ent = $z.Entries | ? { $_.FullName -match "/assets/data/$([regex]::Escape($f))$" } | select -First 1
  if(-not $ent){ "MISSING data/$f"; continue }
  $s=$ent.Open(); $ms=New-Object IO.MemoryStream; $s.CopyTo($ms); $s.Close()
  $h=[BitConverter]::ToString($sha.ComputeHash($ms.ToArray())).Replace('-','').Substring(0,12)
  $rh = if(Test-Path "$R\data\$f"){ (Get-FileHash "$R\data\$f").Hash.Substring(0,12) } else { '-' }
  "{0} bundle={1} repo={2} {3}" -f $f,$h,$rh,$(if($h -eq $rh){'same'}else{''})
}
$bj = $z.Entries | ? { $_.FullName -match '/assets/data/build.json$' } | select -First 1
if($bj){ $rd = New-Object IO.StreamReader($bj.Open()); "build.json: " + $rd.ReadToEnd(); $rd.Close() }
$X = "$C\extracted"; Remove-Item -Recurse -Force $X -EA 0; New-Item -ItemType Directory -Force $X | Out-Null
foreach($ent in $z.Entries){
  if($ent.FullName -match '^(base|assetPackInstallTime)/assets/(.+)$' -and $ent.Name -ne ''){
    $dst = Join-Path $X ($Matches[2] -replace '/','\'); New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
    [IO.Compression.ZipFileExtensions]::ExtractToFile($ent, $dst, $true)
  }
}
$z.Dispose()
"extracted files: " + (Get-ChildItem $X -Recurse -File | measure).Count
scp @K dev@192.168.1.251:/tmp/sweetwin/sp/ageprobe.gd "$X/ageprobe.gd" | Out-Null
New-Item -ItemType Directory -Force "$X\tests" | Out-Null
$tests = 'age_gate_tests.gd','purchase_service_tests.gd','reward_settlement_tests.gd','life_recovery_tests.gd','startup_purchase_tests.gd','rewarded_entries_tests.gd','preview_mode_tests.gd','first_run_tests.gd','game_hud_tests.gd','house_layout_tests.gd','house_stow_tests.gd','number_text_tests.gd','analytics_tests.gd','eligibility_tests.gd','gma_backend_tests.gd'
foreach($t in $tests){ Copy-Item "$R\tests\$t" "$X\tests\$t" -Force }
$Q='C:/work/claude/qa-aab101'; Remove-Item -Recurse -Force $Q -EA 0
function T($name, [string[]]$extra) {
  $a = @('--headless','--path',$X,'--script',"res://$name") + $extra
  $p = Start-Process -FilePath $Godot -ArgumentList $a -PassThru -NoNewWindow -RedirectStandardOutput "$Q/o.txt" -RedirectStandardError "$Q/e.txt"; $null = $p.Handle
  if(-not $p.WaitForExit(600000)){ Stop-Process -Id $p.Id -Force; "$name TIMEOUT"; return }
  "$name exit=$($p.ExitCode) " + ((Get-Content "$Q/o.txt" | ? { $_ -match 'PROBE|checks' } | % { if($_.Length -gt 160){ $_.Substring(0,160) } else { $_ } }) -join ' | ')
  Get-Content "$Q/e.txt" | ? { $_ -match 'SCRIPT ERROR|Parse Error' } | select -First 4
}
New-Item -ItemType Directory -Force $Q | Out-Null
T 'ageprobe.gd' @()
foreach($t in $tests){ $n = $t.Replace('.gd',''); New-Item -ItemType Directory -Force "$Q/$n" | Out-Null; if($t -in 'eligibility_tests.gd','gma_backend_tests.gd'){ T "tests/$t" @() } elseif($t -eq 'life_recovery_tests.gd'){ T "tests/$t" @('--',"--life-qa-root=$Q/$n") } else { T "tests/$t" @('--',"--qa-root=$Q/$n") } }
Remove-Item -Recurse -Force "$X\tests"
"VERIFY DONE"
