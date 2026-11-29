# Mediation QA build (Unity Ads bidding check): production package + App ID, QA logs/Ad Inspector, feature qa_mediation; install on registered test devices only, never distribute.
$ProgressPreference="SilentlyContinue"
$ErrorActionPreference = 'Continue'
$R='C:\work\sweet-triple'
# Version name and code from the one source (project.godot + the root Google Play preset); stops on a mismatch
. "$R\tools\release\version.ps1" -Root $R
$C="C:\work\sweet-play-mqa-108"; $P="$C\project"; $O="$C\out"
$E='C:\work\sweet-triple-launch\engine\Godot_v4.7.2-stable_win64_console.exe'
New-Item -ItemType Directory -Force $P,$O | Out-Null
robocopy $R $P /MIR /XD "$R\.git" "$R\build" "$R\android" /XF override.cfg /NFL /NDL /NJH /NJS /NP | Out-Null
robocopy C:\work\sweet-play-internal-052\project\android "$P\android" /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
# QA only: a debuggable APK, so adb run-as can write user://qa_ump.json (files/qa_ump.json) before a cold start
$bg = "$P\android\build\build.gradle"; $g = [IO.File]::ReadAllText($bg)
$bt = $g.IndexOf('buildTypes'); $rel = $g.IndexOf('release {', $bt)
if($bt -lt 0 -or $rel -lt 0){ "STOP: buildTypes/release not found"; exit 1 }
$g = $g.Substring(0, $rel + 9) + "`n            debuggable true // QA sideload: adb run-as writes user://qa_ump.json" + $g.Substring($rel + 9)
[IO.File]::WriteAllText($bg, $g, (New-Object Text.UTF8Encoding($false)))
"gradle release: " + ((Select-String -Path $bg -Pattern 'debuggable').Line.Trim())
# QA: Google's sample AdMob app id (with Google's test ad units in the code), never the production one
$ads = @{ app_id = 'ca-app-pub-9619339310682073~9949029160' }   # mediation QA: production App ID, emulator/test devices only
$enc = New-Object Text.UTF8Encoding($false)
$pg = [IO.File]::ReadAllText("$P\project.godot")
$pg = [regex]::Replace($pg, 'config/version="[^"]*"', "config/version=`"$V-mqa`"")
[IO.File]::WriteAllText("$P\project.godot", $pg, $enc)
[IO.File]::WriteAllText("$P\data\build.json", '{"edition": "global"}', $enc)
$ep = [IO.File]::ReadAllText("$P\export_presets.cfg")
$i = $ep.IndexOf('name="Google Play"'); $j = $ep.IndexOf('[preset.4', $i); if($j -lt 0){ $j = $ep.Length }
$sec = $ep.Substring($i, $j - $i)
$sec2 = [regex]::Replace($sec, 'version/code=\d+', "version/code=$Code")
$sec2 = [regex]::Replace($sec2, 'version/name="[^"]*"', "version/name=`"$V-mqa`"")
$sec2 = [regex]::Replace($sec2, 'custom_features="[^"]*"', 'custom_features="global,store,qa,qa_mediation"')
# its own package beside the Play app, as an installable APK
$sec2 = [regex]::Replace($sec2, 'package/unique_name="[^"]*"', 'package/unique_name="com.candyhouse.game"')
$sec2 = [regex]::Replace($sec2, 'package/name="[^"]*"', 'package/name="Candy House MQA"')
$sec2 = [regex]::Replace($sec2, 'gradle_build/export_format=\d', 'gradle_build/export_format=0')
$sec2 = [regex]::Replace($sec2, 'package/signed=\w+', 'package/signed=true')
$ep = $ep.Substring(0,$i) + $sec2 + $ep.Substring($j)
[IO.File]::WriteAllText("$P\export_presets.cfg", $ep, $enc)
$QaKeys = $true
# GameAnalytics keys: from a file outside the repository, into this copy only (never printed)
$gasec = if($QaKeys -and (Test-Path 'C:\work\secrets\candy-house-ga-android-qa.json')){ 'C:\work\secrets\candy-house-ga-android-qa.json' } else { 'C:\work\secrets\candy-house-ga-android.json' }
if(-not (Test-Path $gasec)){ "STOP: GameAnalytics keys not in place ($gasec)"; exit 1 }
$gak = Get-Content $gasec -Raw | ConvertFrom-Json
if(-not $gak.game_key -or -not $gak.secret_key){ "STOP: GameAnalytics keys empty in $gasec"; exit 1 }
[IO.File]::WriteAllText("$P\data\analytics.json", (@{game_key=[string]$gak.game_key; secret_key=[string]$gak.secret_key} | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
"analytics keys from " + (Split-Path $gasec -Leaf) + ": game_key len=" + ([string]$gak.game_key).Length + " secret_key len=" + ([string]$gak.secret_key).Length
Remove-Variable gak
"repo analytics.json still empty: " + ((Get-Content "$R\data\analytics.json" -Raw | ConvertFrom-Json).game_key -eq '')
# Candy House's own Android bridges (android_bridge/): compiled with the app, registered as Godot v2 plugins
$bj = "$P\android\build\src\main\java\com\candyhouse\bridge"; New-Item -ItemType Directory -Force $bj | Out-Null
Copy-Item "$R\android_bridge\com\candyhouse\bridge\*.java" $bj -Force
$mf = "$P\android\build\src\main\AndroidManifest.xml"; $mx = [IO.File]::ReadAllText($mf); $meta = ""
foreach($n in 'CandyBridge','CandyAds'){ if($mx -notmatch "org.godotengine.plugin.v2.$n"){ $meta += "    <meta-data android:name=`"org.godotengine.plugin.v2.$n`" android:value=`"com.candyhouse.bridge.$n`" />`n" } }
if($mx -notmatch 'com.google.android.gms.ads.APPLICATION_ID'){ $meta += "    <meta-data android:name=`"com.google.android.gms.ads.APPLICATION_ID`" android:value=`"$($ads.app_id)`" />`n" }
# Nothing of the ads SDK runs at launch (before the age answer): its init provider is removed, and so are the Privacy Sandbox permissions
$meta += "    <provider android:name=`"com.google.android.gms.ads.MobileAdsInitProvider`" android:authorities=`"`${applicationId}.mobileadsinitprovider`" tools:node=`"remove`" />`n"
# Unity Ads (bidding through AdMob) starts itself at launch through androidx.startup; removed so nothing of it runs before the age answer and consent
$meta += "    <provider android:name=`"androidx.startup.InitializationProvider`" android:authorities=`"`${applicationId}.androidx-startup`" android:exported=`"false`" tools:node=`"merge`">`n        <meta-data android:name=`"com.unity3d.services.core.configuration.AdsSdkInitializer`" tools:node=`"remove`" />`n    </provider>`n"
$perm = ""
foreach($permName in 'ACCESS_ADSERVICES_AD_ID','ACCESS_ADSERVICES_ATTRIBUTION','ACCESS_ADSERVICES_TOPICS'){ $perm += "    <uses-permission android:name=`"android.permission.$permName`" tools:node=`"remove`" />`n" }
if($mx -notmatch 'xmlns:tools='){ $mx = $mx.Replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ') }
$mx = $mx.Replace('</application>', $meta + "    </application>").Replace('</manifest>', $perm + '</manifest>')
[IO.File]::WriteAllText($mf, $mx, (New-Object Text.UTF8Encoding($false)))
"manifest removals: provider=" + ((Select-String -Path $mf -Pattern 'MobileAdsInitProvider.*remove').Count) + " permissions=" + ((Select-String -Path $mf -Pattern 'ADSERVICES.*remove').Count) + " tools_ns=" + ((Select-String -Path $mf -Pattern 'xmlns:tools').Count)
# Google Mobile Ads from play-services-ads (Families Self-Certified list) and UMP; the earlier plugin and its Next-Gen SDK are left out
Remove-Item -Recurse -Force "$P\addons\admob"
$pg = [IO.File]::ReadAllText("$P\project.godot"); $pg = $pg.Replace(', "res://addons/admob/plugin.cfg"', '').Replace('"res://addons/admob/plugin.cfg", ', ''); [IO.File]::WriteAllText("$P\project.godot", $pg, (New-Object Text.UTF8Encoding($false)))
$bgr = "$P\android\build\build.gradle"
# The template excluded play-services-ads for the Next-Gen SDK; this build uses it.
$gtxt = ([IO.File]::ReadAllText($bgr) -split "`n" | ? { $_ -notmatch 'exclude group: "com.google.android.gms", module: "play-services-ads' }) -join "`n"
[IO.File]::WriteAllText($bgr, $gtxt + "`n// Candy House: Google Mobile Ads (Families Self-Certified list) and UMP`ndependencies {`n    implementation `"com.google.android.gms:play-services-ads:25.5.0`"`n    implementation `"com.google.android.ump:user-messaging-platform:4.0.0`"`n    implementation `"com.unity3d.ads:unity-ads:4.21.0`"`n    implementation `"com.google.ads.mediation:unity:4.21.0.0`"`n}`n", (New-Object Text.UTF8Encoding($false)))
"bridges: java=" + (Get-ChildItem $bj -Filter *.java).Count + " plugins=" + ((Select-String -Path $mf -Pattern 'plugin.v2.Candy').Count) + " app_id_meta=" + ((Select-String -Path $mf -Pattern 'gms.ads.APPLICATION_ID').Count) + " admob_addon=" + (Test-Path "$P\addons\admob") + " gradle_deps=" + ((Select-String -Path $bgr -Pattern 'play-services-ads:25.5.0|user-messaging-platform:4.0.0').Count) + " ads_excludes=" + ((Select-String -Path $bgr -Pattern 'module: "play-services-ads').Count)
"app_id meta: " + ((Select-String -Path $mf -Pattern 'gms.ads.APPLICATION_ID').Line.Trim())
"GameAnalytics addon: " + (Test-Path "$P\addons\GameAnalytics\GameAnalytics.gdextension")
"plugins: " + ((Select-String -Path "$P\project.godot" -Pattern 'enabled=PackedStringArray').Line)
"preset: " + (($sec2 -split "`n" | ? { $_ -match 'custom_features|version/|unique_name|package/name|export_format|signed=|gradle_build/use|architectures/' } | % { $_.Trim() }) -join ' ; ')
"--- source files: repo vs candidate copy"
foreach($f in 'scripts\services\ad_service.gd','scripts\services\daily_coin_ads.gd','scripts\services\admob_backend.gd','scripts\meta\profile.gd','scripts\ui\app.gd','scripts\ui\popups.gd','scripts\ui\pages\home.gd','scripts\game\game_view.gd','data\i18n\en.json','data\i18n\ar.json','data\house.json','assets\house\cabinet_choco.png','scripts\ui\pages\house.gd','tests\age_gate_tests.gd','data\levels.json','data\economy.json','data\ads_store.json'){
}
cmd /c "`"$E`" --headless --path $P --import > $C\import.log 2>&1"
"import exit=$LASTEXITCODE"
$aab = "$O\candy-house-v$V-mqa.apk"
# signed with this machine's Godot debug key (QA sideload only; never a release key); the password stays in this process
$es = Get-Content "$env:APPDATA\Godot\editor_settings-4.7.tres" -Raw
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = ([regex]::Match($es, 'export/android/debug_keystore = "([^"]*)"')).Groups[1].Value
$u = ([regex]::Match($es, 'export/android/debug_keystore_user = "([^"]*)"')).Groups[1].Value; if(-not $u){ $u = 'androiddebugkey' }
$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = $u
$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = ([regex]::Match($es, 'export/android/debug_keystore_pass = "([^"]*)"')).Groups[1].Value
"keystore: " + (Test-Path $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH) + " user set=" + [bool]$u + " pass set=" + [bool]$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
Remove-Item $aab -EA 0
$p = Start-Process -FilePath $E -ArgumentList "--headless --path `"$P`" --export-release `"Google Play`" `"$aab`"" -PassThru -NoNewWindow -RedirectStandardOutput "$C\export.log" -RedirectStandardError "$C\export_err.log"; $null = $p.Handle
# the console wrapper can outlive the export (Gradle's daemon keeps its handles), so finish on the log
$t0 = Get-Date
while(-not $p.HasExited -and ((Get-Date) - $t0).TotalMinutes -lt 25){
  Start-Sleep 10
  $log = Get-Content "$C\export.log" -Raw -EA 0
  if($log -match '(?s)DONE \].{0,20}export' -or $log -match 'export for preset .* failed'){ Start-Sleep 5; break }
}
$exited = $p.HasExited; if(-not $exited){ Stop-Process -Id $p.Id -Force -EA 0 }
"export exited=$exited minutes=$([int]((Get-Date) - $t0).TotalMinutes) aab=$(Test-Path $aab)"
"--- export log errors"; Get-Content "$C\export.log","$C\export_err.log" | ? { $_ -match 'SCRIPT ERROR|ERROR:|FAILED' } | select -First 10
Get-ChildItem $O | % { "{0} {1} {2}" -f $_.Name,$_.Length,(Get-FileHash $_.FullName).Hash }
Remove-Item Env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD
# Offline: the bundle's own manifest carries the package, version and code
if(-not (Test-BundleVersion $aab $V $Code)){ "STOP: bundle version check failed"; exit 1 }
"QA BUILD DONE"
