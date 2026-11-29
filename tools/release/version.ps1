# The one version source for every Android build of Candy House: the name is
# project.godot's config/version, the code is the root "Google Play" export
# preset's version/code, and every root preset that builds com.candyhouse.game
# must carry that same name and code (tests/release_version_tests.gd checks
# the same offline). A release script dot-sources this file instead of typing
# its own version:
#   . "$R\tools\release\version.ps1" -Root $R      # sets $V and $Code, or stops
# and after the export confirms the bundle offline:
#   if(-not (Test-BundleVersion $aab $V $Code)){ exit 1 }
param([string]$Root = 'C:\work\sweet-triple')
$script:Package = 'com.candyhouse.game'
$pg = [IO.File]::ReadAllText("$Root\project.godot")
$m = [regex]::Match($pg, '(?m)^config/version="([^"]+)"')
if(-not $m.Success){ "STOP: no config/version in project.godot"; exit 1 }
$V = $m.Groups[1].Value
$ep = [IO.File]::ReadAllText("$Root\export_presets.cfg")
$Code = $null
foreach($sec in [regex]::Split($ep, '(?m)^(?=\[preset\.\d+\]\r?$)')){
  if($sec -notmatch "(?m)^package/unique_name=`"$([regex]::Escape($script:Package))`"\r?$"){ continue }
  $n = [regex]::Match($sec, '(?m)^name="([^"]*)"').Groups[1].Value
  $vn = [regex]::Match($sec, '(?m)^version/name="([^"]*)"').Groups[1].Value
  $vc = [int][regex]::Match($sec, '(?m)^version/code=(\d+)').Groups[1].Value
  if($vn -ne $V){ "STOP: root preset '$n' is version $vn, project.godot is $V"; exit 1 }
  if($n -eq 'Google Play'){ $Code = $vc }
  elseif($Code -ne $null -and $vc -ne $Code){ "STOP: root preset '$n' has code $vc, Google Play has $Code"; exit 1 }
}
if($Code -eq $null -or $Code -lt 1){ "STOP: no Google Play preset for $script:Package"; exit 1 }
foreach($sec in [regex]::Split($ep, '(?m)^(?=\[preset\.\d+\]\r?$)')){
  if($sec -match "(?m)^package/unique_name=`"$([regex]::Escape($script:Package))`"\r?$" -and [int][regex]::Match($sec, '(?m)^version/code=(\d+)').Groups[1].Value -ne $Code){
    "STOP: a root preset for $script:Package has a code other than $Code"; exit 1
  }
}
"version source: $script:Package $V ($Code) from project.godot and the root Google Play preset"

# Offline: the bundle's own manifest names this package, version and code.
function Test-BundleVersion([string]$Aab, [string]$Name, [int]$Number,
    [string]$Java = 'C:\work\android\jdk\jdk-17.0.21+9\bin\java.exe',
    [string]$Bundletool = 'C:\work\sweet-play-internal-052\bundletool-all-1.18.3.jar') {
  if(-not (Test-Path $Aab)){ "BUNDLE CHECK FAILED: $Aab missing"; return $false }
  $xml = (& $Java -jar $Bundletool dump manifest --bundle $Aab 2>&1) -join "`n"
  $pk = [regex]::Match($xml, 'package="([^"]*)"').Groups[1].Value
  $vc = [regex]::Match($xml, 'android:versionCode="(\d+)"').Groups[1].Value
  $vn = [regex]::Match($xml, 'android:versionName="([^"]*)"').Groups[1].Value
  $ok = ($pk -eq $script:Package) -and ($vc -eq "$Number") -and ($vn -eq $Name)
  "bundle manifest: package=$pk versionName=$vn versionCode=$vc expected $script:Package $Name ($Number) -> " + $(if($ok){ 'OK' } else { 'MISMATCH' })
  return $ok
}
