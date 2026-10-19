param(
 [Parameter(Mandatory=$true)][string]$Player,
 [Parameter(Mandatory=$true)][string]$ServerRoot,
 [Parameter(Mandatory=$true)][string]$Node,
 [Parameter(Mandatory=$true)][string]$OutputDirectory,
 [switch]$Smoke
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class EastwindPerformanceWindow {
 [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
 [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr window, out Rect rect);
 [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
}
'@
$utf8 = New-Object Text.UTF8Encoding($false)
$Player = (Resolve-Path $Player).Path
$ServerRoot = (Resolve-Path $ServerRoot).Path
$Node = (Resolve-Path $Node).Path
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
if (Test-Path $OutputDirectory) { throw 'Use a new output directory; existing results are never overwritten' }
New-Item $OutputDirectory -ItemType Directory | Out-Null
$data = Join-Path $env:TEMP ('eastwind-performance-' + [guid]::NewGuid().ToString('N'))
New-Item $data -ItemType Directory | Out-Null
$server = $null
$client = $null
$heldKey = 0
$window = $null
$elapsed = [Diagnostics.Stopwatch]::new()
$nextHeartbeat = 0.0
$movementSeconds = 600
$totalSeconds = 1800
if ($Smoke) { $movementSeconds = 12; $totalSeconds = 45 }
$samples = New-Object Collections.Generic.List[object]
$actions = New-Object Collections.Generic.List[object]
$movementFps = @()
$engineLog = Join-Path $OutputDirectory 'player.log'
$readSave = Join-Path $PSScriptRoot 'read-save.cjs'
$username = 'perf_' + [guid]::NewGuid().ToString('N').Substring(0,16)
$password = 'local-performance-only-12345'
$database = Join-Path $data 'server.sqlite'

function Write-Event([string]$kind, $details) {
 $entry = @{ elapsedSeconds=[math]::Round($elapsed.Elapsed.TotalSeconds,3); event=$kind; details=$details }
 $actions.Add($entry)
 [IO.File]::AppendAllText((Join-Path $OutputDirectory 'events.jsonl'), (($entry | ConvertTo-Json -Depth 8 -Compress) + "`n"), $utf8)
 Write-Host ($entry | ConvertTo-Json -Depth 8 -Compress)
}
function Assert-Running {
 $client.Refresh(); $server.Refresh()
 if ($client.HasExited) { throw ('Player exited during acceptance: ' + $client.ExitCode) }
 if ($server.HasExited) { throw ('Isolated server exited during acceptance: ' + $server.ExitCode) }
 if ($elapsed.Elapsed.TotalSeconds -ge $script:nextHeartbeat) {
  $script:nextHeartbeat = $elapsed.Elapsed.TotalSeconds + 30
  Write-Event 'heartbeat' @{ playerPid=$client.Id; serverPid=$server.Id; workingSetBytes=$client.WorkingSet64 }
 }
}
function Wait-Game([double]$seconds) {
 $end = $elapsed.Elapsed.TotalSeconds + $seconds
 while ($elapsed.Elapsed.TotalSeconds -lt $end) { Assert-Running; Start-Sleep -Milliseconds 100 }
}
function Find-Control([string]$name) {
 $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, $name)
 return $window.FindFirst([System.Windows.Automation.TreeScope]::Descendants,$condition)
}
function Wait-Control([string]$name) {
 $deadline = $elapsed.Elapsed.TotalSeconds + 15
 do {
  Assert-Running
  $element = Find-Control $name
  if ($null -ne $element) { return $element }
  Start-Sleep -Milliseconds 100
 } while ($elapsed.Elapsed.TotalSeconds -lt $deadline)
 throw ('Native control missing: ' + $name)
}
function Invoke-Control([string]$name) {
 $element = Wait-Control $name
 if (-not $element.Current.IsEnabled) { throw ('Native control disabled: ' + $name) }
 $element.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
 Wait-Game 0.25
}
function Set-Field([string]$name,[string]$value) {
 $element = Wait-Control $name
 $element.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($value)
}
function Key([int]$code,[int]$scan,[bool]$down) {
 $message = 0x101
 $flags = 1 -bor ($scan -shl 16)
 if ($down) { $message=0x100 } else { $flags=$flags -bor 0xC0000000 }
 if (-not [EastwindPerformanceWindow]::PostMessage($client.MainWindowHandle,$message,[IntPtr]$code,[IntPtr]([long]$flags))) { throw 'Targeted keyboard event failed' }
}
function Release-Movement {
 if ($script:heldKey -ne 0 -and $client -and -not $client.HasExited) {
  Key $script:heldKey $(if ($script:heldKey -eq 0x41) { 0x1E } else { 0x20 }) $false
 }
 $script:heldKey=0
}
function Read-Save {
 $text = & $Node $readSave $ServerRoot $database $username
 if ($LASTEXITCODE -ne 0) { throw 'Read-only synthetic save observation failed' }
 return ($text | ConvertFrom-Json)
}
function Read-EngineLog {
 $stream=[IO.File]::Open($engineLog,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
 $reader=New-Object IO.StreamReader($stream)
 try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}
function Read-Fps {
 if (-not (Test-Path $engineLog)) { return @() }
 $text = Read-EngineLog
 return @([regex]::Matches($text,'Project FPS: ([0-9]+) \(([0-9.]+) mspf\)') | ForEach-Object { [int]$_.Groups[1].Value })
}
function Close-Panel { Invoke-Control '返回校园  Esc' }

try {
 $env:DATA_DIR = Join-Path $data 'server-data'
 $env:DATABASE_PATH = $database
 $env:NODE_ENV = 'production'
 $env:LOG_LEVEL = 'silent'
 $env:HOST = '127.0.0.1'
 $env:ASR_URL=''; $env:ASR_KEY=''; $env:LLM_URL=''; $env:LLM_KEY=''
 $env:ADMIN_TOKEN = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
 $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback,0)
 $listener.Start(); $port=$listener.LocalEndpoint.Port; $listener.Stop()
 $env:PORT = [string]$port
 $server = Start-Process $Node -ArgumentList 'server/dist/server.js' -WorkingDirectory $ServerRoot -PassThru -RedirectStandardOutput (Join-Path $OutputDirectory 'server.stdout.log') -RedirectStandardError (Join-Path $OutputDirectory 'server.stderr.log')
 $url='http://127.0.0.1:' + $port
 $health=$null
 for ($i=0;$i -lt 100;$i++) {
  if ($server.HasExited) { throw 'Isolated emitted server failed to start' }
  try { $health=Invoke-RestMethod ($url+'/healthz') -TimeoutSec 1; break } catch { Start-Sleep -Milliseconds 100 }
 }
 if (-not $health -or $health.migrationVersion -ne 3 -or $health.providers.asr -or $health.providers.llm) { throw 'Unexpected isolated server health' }
 $env:APPDATA = Join-Path $data 'roaming'
 $env:LOCALAPPDATA = Join-Path $data 'local'
 $userDirectory = Join-Path $env:APPDATA 'Godot\app_userdata\东风学园 Eastwind Academy'
 New-Item $userDirectory,$env:LOCALAPPDATA -ItemType Directory -Force | Out-Null
 [IO.File]::WriteAllText((Join-Path $userDirectory 'settings.cfg'), ("[network]`nurl=`"$url`"`n[audio]`nvolume=0.0`nmusic_enabled=false`n"), $utf8)
 $portable = Join-Path $data 'portable'
 New-Item $portable -ItemType Directory | Out-Null
 $portableExe = Join-Path $portable 'EastwindAcademy.exe'
 Copy-Item $Player $portableExe
 # Only flush logging so FPS lines can be bounded to the measured movement.
 # No gameplay setting, embedded resource or program byte is changed.
 [IO.File]::WriteAllText((Join-Path $portable 'override.cfg'), "[application]`nrun/flush_stdout_on_print=true`n", $utf8)
 $sourceHash = (Get-FileHash $Player -Algorithm SHA256).Hash
 if ((Get-FileHash $portableExe -Algorithm SHA256).Hash -ne $sourceHash) { throw 'Portable EXE differs from selected build' }
 $arguments = '--windowed --resolution 1280x720 --accessibility always --print-fps --log-file "' + $engineLog + '"'
 $client = Start-Process $portableExe -ArgumentList $arguments -PassThru -RedirectStandardOutput (Join-Path $OutputDirectory 'player.stdout.log') -RedirectStandardError (Join-Path $OutputDirectory 'player.stderr.log')
 # Keep the process handle open so Windows retains its exit code after close.
 $clientHandle=$client.Handle
 $elapsed.Start()
 for ($i=0;$i -lt 100;$i++) {
  Assert-Running
  $client.Refresh()
  if ($client.MainWindowHandle -ne [IntPtr]::Zero) { break }
  Start-Sleep -Milliseconds 100
 }
 $window=[System.Windows.Automation.AutomationElement]::FromHandle($client.MainWindowHandle)
 Set-Field '用户名（3–32字）' $username
 Set-Field '密码（至少10字）' $password
 Invoke-Control '创建账号'
 $null=Wait-Control '课程'
 Wait-Game 10
 $rect=New-Object EastwindPerformanceWindow+Rect
 if (-not [EastwindPerformanceWindow]::GetClientRect($client.MainWindowHandle,[ref]$rect)) { throw 'Cannot inspect native client dimensions' }
 $width=$rect.Right-$rect.Left; $height=$rect.Bottom-$rect.Top
 if ($width -ne 1280 -or $height -ne 720) { throw ("Unexpected native client size: ${width}x${height}") }
 $baseline=Read-Save
 $fpsOffset=@(Read-Fps).Count
 if ($fpsOffset -lt 3) { throw 'No streaming engine FPS; refusing to start an unmeasured long run' }
 $machine=@{
  osVersion=[Environment]::OSVersion.VersionString
  cpu=@(Get-CimInstance Win32_Processor | Select-Object -ExpandProperty Name)
  memoryBytes=(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory
  video=@(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion)
  windowDpi=[EastwindPerformanceWindow]::GetDpiForWindow($client.MainWindowHandle)
  clientPixels=@($width,$height)
 }
 $machine | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $OutputDirectory 'machine.json') -Encoding UTF8
 $fpsOffset=@(Read-Fps).Count
 $movementStart=$elapsed.Elapsed.TotalSeconds
 $nextDirection=$movementStart
 $nextSample=$movementStart
 Write-Event 'movement_begin' @{ durationSeconds=$movementSeconds; originalExeSha256=$sourceHash; isolatedUserData=$true }
 while ($elapsed.Elapsed.TotalSeconds - $movementStart -lt $movementSeconds) {
  Assert-Running
  if ($elapsed.Elapsed.TotalSeconds -ge $nextDirection) {
   $newKey=0x44
   if ($heldKey -eq 0x44) { $newKey=0x41 }
   Release-Movement
   Key $newKey $(if ($newKey -eq 0x41) { 0x1E } else { 0x20 }) $true
   $heldKey=$newKey
   $nextDirection=$elapsed.Elapsed.TotalSeconds+3
  }
  if ($elapsed.Elapsed.TotalSeconds -ge $nextSample) {
   $state=Read-Save
   $samples.Add(@{ elapsedSeconds=$elapsed.Elapsed.TotalSeconds; position=$state.position; revision=$state.revision; workingSetBytes=$client.WorkingSet64 })
   $nextSample=$elapsed.Elapsed.TotalSeconds+2
   if ($samples.Count -eq 4) {
    $maxDisplacement=($samples | ForEach-Object { [math]::Abs($_.position.x-$baseline.position.x) } | Measure-Object -Maximum).Maximum
    if ($maxDisplacement -lt 50) { throw 'Targeted movement did not change the persisted player position' }
   }
  }
  Start-Sleep -Milliseconds 100
 }
 Release-Movement
 $movementEnd=$elapsed.Elapsed.TotalSeconds
 $allFps=@(Read-Fps)
 if ($allFps.Count -gt $fpsOffset) { $movementFps=@($allFps[$fpsOffset..($allFps.Count-1)]) }
 if ($movementFps.Count -lt $movementSeconds-5) { throw ('Insufficient movement FPS samples: ' + $movementFps.Count) }
 $average=($movementFps | Measure-Object -Average).Average
 if ($average -lt 50) { throw ('Movement FPS is below 50: ' + $average) }
 $changed=0
 for ($i=1;$i -lt $samples.Count;$i++) { if ([math]::Abs($samples[$i].position.x-$samples[$i-1].position.x) -gt 4) { $changed++ } }
 if ($changed -lt ($samples.Count-1)*0.75) { throw 'Saved positions do not show sustained movement' }
 Write-Event 'movement_end' @{ wallSeconds=$movementEnd-$movementStart; engineFpsSamples=$movementFps.Count; meanFps=$average; changedPositionSamples=$changed; totalPositionSamples=$samples.Count }
 $cycle=0
 while ($elapsed.Elapsed.TotalSeconds-$movementStart -lt $totalSeconds) {
  foreach ($name in @('课程','课堂纪要','角色与编队','探索日志','设置')) {
   Invoke-Control $name
   $null=Wait-Control '返回校园  Esc'
   Write-Event 'panel_open' @{ name=$name; cycle=$cycle }
   Wait-Game $(if ($Smoke) { 0.5 } else { 2 })
   Close-Panel
   if ($elapsed.Elapsed.TotalSeconds-$movementStart -ge $totalSeconds) { break }
  }
  if ($elapsed.Elapsed.TotalSeconds-$movementStart -ge $totalSeconds) { break }
  Key 0x44 0x20 $true; $heldKey=0x44
  Wait-Game 1
  Release-Movement
  Key 0x41 0x1E $true; $heldKey=0x41
  Wait-Game 1
  Release-Movement
  $cycle++
 }
 $playSeconds=$elapsed.Elapsed.TotalSeconds-$movementStart
 # Exercise restoration after minimizing only after the uninterrupted FPS phase.
 [EastwindPerformanceWindow]::ShowWindow($client.MainWindowHandle,6) | Out-Null
 Wait-Game 2
 if (-not [EastwindPerformanceWindow]::IsIconic($client.MainWindowHandle)) { throw 'Native window did not minimize' }
 [EastwindPerformanceWindow]::ShowWindow($client.MainWindowHandle,9) | Out-Null
 if ([EastwindPerformanceWindow]::IsIconic($client.MainWindowHandle)) { throw 'Native window did not restore' }
 $null=Wait-Control '课程'
 Wait-Game 2
 $client.CloseMainWindow() | Out-Null
 if (-not $client.WaitForExit(15000)) { throw 'Native checkpoint exit did not finish' }
 if ($client.ExitCode -ne 0) { throw ('Player failed on exit: ' + $client.ExitCode) }
 $final=Read-Save
 $log=Read-EngineLog
 if ($log -match 'SCRIPT ERROR|Parse Error|ERROR:') { throw 'Native runtime logged an error' }
 $result=@{
  status='PASS'; smoke=[bool]$Smoke; originalExeSha256=$sourceHash
  playerKind='standalone release EXE'; embeddedResourcesChanged=$false
  isolatedUserData=$true; providersCalled=$false; configuredClientPixels=@($width,$height)
  movementWallSeconds=$movementEnd-$movementStart; stabilityWallSeconds=$playSeconds
  movementFpsSamples=$movementFps.Count; movementMeanFps=$average
  movementMinFps=($movementFps | Measure-Object -Minimum).Minimum
  persistedPositionSamples=$samples.Count; changedPositionSamples=$changed
  panelOpens=@($actions | Where-Object { $_.event -eq 'panel_open' }).Count
  minimizeRestore=$true; checkpointExitCode=$client.ExitCode; finalSave=$final
  boundaries=@('local development host; not a clean PC','temporary art; music muted','UI Automation enabled; stdout flushing enabled','cyclic movement and five panels; no hardware recording or suspend','does not confirm 125%/150% DPI or full manual acceptance')
 }
 $result | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $OutputDirectory 'result.json') -Encoding UTF8
 $samples | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $OutputDirectory 'movement-samples.json') -Encoding UTF8
 $movementFps | ConvertTo-Json | Set-Content (Join-Path $OutputDirectory 'movement-fps.json') -Encoding UTF8
 Write-Event 'completed' $result
} catch {
 @{status='FAIL'; smoke=[bool]$Smoke; error=$_.Exception.Message; elapsedSeconds=$elapsed.Elapsed.TotalSeconds} | ConvertTo-Json | Set-Content (Join-Path $OutputDirectory 'result.json') -Encoding UTF8
 throw
} finally {
 Release-Movement
 if ($client -and -not $client.HasExited) { Stop-Process -Id $client.Id; $client.WaitForExit() }
 if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id; $server.WaitForExit() }
 if (Test-Path $data) { Remove-Item $data -Recurse -Force }
}
