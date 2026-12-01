# Runs one heavy release step (Godot export, Gradle, signing) under the win-orca build queue.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tools\release\run_heavy.ps1 <script.ps1> [args...]
# - waits for C:\work\_tools\buildlock.ps1 (one heavy job on the machine at a time) and always releases it;
# - runs at BelowNormal priority (child processes inherit it);
# - Gradle: no daemon left behind, at most 4 workers.
param([Parameter(Mandatory=$true)][string]$Script, [Parameter(ValueFromRemainingArguments=$true)]$Rest)
$lock = 'C:\work\_tools\buildlock.ps1'
& powershell -NoProfile -ExecutionPolicy Bypass -File $lock acquire candy-house
try {
  try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch {}
  $env:GRADLE_OPTS = '-Dorg.gradle.daemon=false -Dorg.gradle.workers.max=4'
  & $Script @Rest
} finally {
  & powershell -NoProfile -ExecutionPolicy Bypass -File $lock release candy-house
}