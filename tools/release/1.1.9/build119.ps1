"repo version: " + ((Select-String -Path C:\work\sweet-triple\project.godot -Pattern "config/version=").Line)
$V='1.1.9'; $Prev='1.1.9'; $PrevDesk='1.0.6'
if(-not ([IO.File]::ReadAllText('C:\work\sweet-triple\project.godot')).Contains('config/version="' + $Prev + '"')){ "STOP: repo version is not $Prev"; exit 1 }
$K='-i','C:/Users/Administrator/.ssh/orca_claude_251','-P','2222','-o','BatchMode=yes'
$Proj='C:\work\sweet-triple'
$E='C:\work\sweet-triple-launch\engine\Godot_v4.7.2-stable_win64_console.exe'
Set-Location $Proj
# desktop build
$W="C:\work\sweet-triple-win-$V"; $Out="C:\work\SweetTriple-Windows\v$V"
$pg = [IO.File]::ReadAllText("$Proj\project.godot"); $pg = $pg.Replace("config/version=`"$Prev`"", "config/version=`"$V`""); [IO.File]::WriteAllText("$Proj\project.godot", $pg, (New-Object Text.UTF8Encoding($false)))
robocopy $Proj "$W\project" /MIR /XD .git build /XF override.cfg export_presets.cfg /NFL /NDL /NJH /NJS /NP | Out-Null
$pg = [IO.File]::ReadAllText("$W\project\project.godot")
$pg = $pg.Replace("config/version=`"$V`"", "config/version=`"$V`"`nconfig/use_custom_user_dir=true`nconfig/custom_user_dir_name=`"SweetTriple Windows Preview/v$V`"")
if($pg -notmatch 'window_width_override'){ $pg = $pg.Replace('window/size/viewport_height=1920', "window/size/viewport_height=1920`nwindow/size/window_width_override=540`nwindow/size/window_height_override=960") }
[IO.File]::WriteAllText("$W\project\project.godot", $pg, (New-Object Text.UTF8Encoding($false)))
$ep = [IO.File]::ReadAllText('C:\work\sweet-triple-win-preview-0.4.3-20261122\project\export_presets.cfg')
$ep = $ep.Replace('C:/work/SweetTriple-Windows/v0.4.3/SweetTriple.exe', "C:/work/SweetTriple-Windows/v$V/SweetTriple.exe").Replace('0.4.3.0', "$V.0")
$ep = [regex]::Replace($ep, 'application/icon="[^"]*"', 'application/icon="res://assets/brand/app_icon.ico"')
[IO.File]::WriteAllText("$W\project\export_presets.cfg", $ep, (New-Object Text.UTF8Encoding($false)))
New-Item -ItemType Directory -Force $Out | Out-Null
cmd /c "`"$E`" --headless --path `"$W\project`" --import 2>&1" | Out-Null
cmd /c "`"$E`" --headless --path `"$W\project`" --export-release `"Windows Preview`" `"$Out/SweetTriple.exe`" 2>&1" | Out-Null
Copy-Item "$Proj\assets\brand\app_icon.ico" "$Out\app_icon.ico" -Force
Get-ChildItem $Out | % { "{0} {1}" -f $_.Name,$_.Length }
$Old="$env:APPDATA\SweetTriple Windows Preview\v$PrevDesk\profile.json"; $NewDir="$env:APPDATA\SweetTriple Windows Preview\v$V"
New-Item -ItemType Directory -Force $NewDir | Out-Null
if(-not (Test-Path "$NewDir\profile.json")){ Copy-Item $Old "$NewDir\profile.json" }
"coins: " + (Get-Content "$NewDir\profile.json" -Raw | ConvertFrom-Json).coins
$d=[Environment]::GetFolderPath('Desktop'); $ws = New-Object -ComObject WScript.Shell
$s = $ws.CreateShortcut("$d\甜蜜三连 v$V.lnk"); $s.TargetPath = "$Out\SweetTriple.exe"; $s.WorkingDirectory = $Out; $s.IconLocation = "$Out\app_icon.ico,0"; $s.Save()
# the previous shortcut is kept in C:\work\backup\lnk before it leaves the desktop
New-Item -ItemType Directory -Force C:\work\backup\lnk | Out-Null
if(Test-Path "$d\甜蜜三连 v$PrevDesk.lnk"){ Copy-Item "$d\甜蜜三连 v$PrevDesk.lnk" C:\work\backup\lnk\ -Force; Remove-Item "$d\甜蜜三连 v$PrevDesk.lnk" }
Get-ChildItem $d -Filter '甜蜜三连*.lnk' | % Name
