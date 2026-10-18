$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$inputRoot = 'C:\EastwindInput'
$outputRoot = 'C:\EastwindOutput'
$manifest = Get-Content (Join-Path $inputRoot 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$report = [ordered]@{ jobId=$manifest.jobId; status='running'; phase='guard'; checks=@(); startedAt=(Get-Date).ToUniversalTime().ToString('o') }
function Save-Report {
  $report.updatedAt = (Get-Date).ToUniversalTime().ToString('o')
  [IO.File]::WriteAllText((Join-Path $outputRoot 'result.json'),($report | ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))
}
function Phase([string]$name) { $report.phase=$name; Save-Report }
function Check([bool]$condition,[string]$name) {
  if (-not $condition) { throw "Check failed: $name" }
  $report.checks += $name
  Save-Report
}
function Digest([string]$path) { (Get-FileHash $path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Run-Player([string]$exe,[string]$name) {
  $log = Join-Path $outputRoot ($name+'.log')
  $startInfo = New-Object Diagnostics.ProcessStartInfo
  $startInfo.FileName=$exe
  $startInfo.Arguments='--headless --quit-after 60 --log-file "'+$log+'"'
  $startInfo.UseShellExecute=$false; $startInfo.CreateNoWindow=$true
  $taskProcess=New-Object Diagnostics.Process
  $taskProcess.StartInfo=$startInfo
  [void]$taskProcess.Start()
  if (-not $taskProcess.WaitForExit(60000)) { $taskProcess.Kill(); throw "$name did not exit in 60 seconds" }
  $exitCode=$taskProcess.ExitCode
  Check ($exitCode -eq 0) "$name standalone exit code 0"
  Check ((Test-Path $log) -and (Get-Content $log -Raw -Encoding UTF8) -notmatch 'SCRIPT ERROR|ERROR:') "$name runtime log"
  $taskProcess.Dispose()
}
function Run-Installer([string]$exe,[string]$directory) {
  $startInfo=New-Object Diagnostics.ProcessStartInfo
  $startInfo.FileName=$exe; $startInfo.Arguments="/S /D=$directory"
  $startInfo.UseShellExecute=$false; $startInfo.CreateNoWindow=$true
  $taskProcess=New-Object Diagnostics.Process
  $taskProcess.StartInfo=$startInfo; [void]$taskProcess.Start()
  if (-not $taskProcess.WaitForExit(120000)) { $taskProcess.Kill(); throw 'Installer timed out' }
  if ($taskProcess.ExitCode -ne 0) { throw "Installer failed: $($taskProcess.ExitCode)" }
}
function Uninstall([string]$directory) {
  $taskProcess=Start-Process (Join-Path $directory 'Uninstall.exe') -ArgumentList '/S' -PassThru
  [void]$taskProcess.WaitForExit(120000)
  for($index=0;$index -lt 300;$index++) {
    if (-not (Test-Path (Join-Path $directory 'EastwindAcademy.exe')) -and -not (Test-Path 'HKCU:\Software\EastwindAcademy')) { return }
    Start-Sleep -Milliseconds 100
  }
  throw 'Uninstaller did not remove the application and registration'
}

try {
  # A host-side invocation must stop before any installer, registry or data write.
  if ($env:USERNAME -ne 'WDAGUtilityAccount' -or -not (Test-Path 'C:\Users\WDAGUtilityAccount') -or -not (Test-Path (Join-Path $inputRoot 'SANDBOX-ONLY.marker'))) {
    throw 'Refusing to run outside Windows Sandbox WDAGUtilityAccount'
  }
  Check ((Get-Content (Join-Path $inputRoot 'SANDBOX-ONLY.marker') -Raw).Trim() -eq $manifest.jobId) 'sandbox identity and mapped marker'
  foreach($payload in $manifest.payloadSha256.PSObject.Properties) {
    Check ((Digest (Join-Path $inputRoot $payload.Name)) -eq $payload.Value) ('input checksum '+$payload.Name)
  }
  $report.environment=[ordered]@{user=$env:USERNAME;os=(Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,OSArchitecture);network='disabled by WSB';vm=$true}
  $env:Path='C:\Windows\System32;C:\Windows'
  Check (-not (Get-Command node,godot,cl,gcc,make -ErrorAction SilentlyContinue)) 'no Node, Godot or C/C++ toolchain on initial PATH'
  Check (-not (Test-Path 'HKCU:\Software\EastwindAcademy')) 'no pre-existing game installation'
  Phase 'player-portable'
  $portable='C:\东风验收\中文便携目录'
  $installed='C:\东风验收\中文安装目录'
  New-Item $portable -ItemType Directory -Force | Out-Null
  Expand-Archive (Join-Path $inputRoot 'player.zip') $portable -Force
  Check ((Digest (Join-Path $portable 'EastwindAcademy.exe')) -eq $manifest.playerSha256) 'portable executable checksum'
  Run-Player (Join-Path $portable 'EastwindAcademy.exe') 'portable'
  Phase 'baseline-install'
  Run-Installer (Join-Path $inputRoot 'baseline-setup.exe') $installed
  $baselineHash=Digest (Join-Path $installed 'EastwindAcademy.exe')
  Check ($baselineHash -ne $manifest.playerSha256) 'upgrade baseline uses a different player build'
  $userData=Join-Path $env:APPDATA 'Godot\app_userdata\东风学园 Eastwind Academy'
  New-Item $userData -ItemType Directory -Force | Out-Null
  $canary=Join-Path $userData ('sandbox-'+$manifest.jobId+'.txt')
  [IO.File]::WriteAllText($canary,'retained client data')
  Phase 'upgrade-install'
  Run-Installer (Join-Path $inputRoot 'latest-setup.exe') $installed
  Check ((Digest (Join-Path $installed 'EastwindAcademy.exe')) -eq $manifest.playerSha256) 'upgrade installed the current executable'
  Check (Test-Path $canary) 'upgrade preserved client data'
  $registration=Get-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\EastwindAcademy'
  Check ($registration.GetValue('UninstallString') -eq ('"'+$installed+'\Uninstall.exe"')) 'quoted uninstall registration'
  Check (Test-Path (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\EastwindAcademy\东风学园.lnk')) 'start menu shortcut'
  $audioManifest=Get-Content (Join-Path $installed 'audio-tools\build-manifest.json') -Raw | ConvertFrom-Json
  foreach($tool in @('ffmpeg.exe','ffprobe.exe')) {
    Check ((Digest (Join-Path $installed ('audio-tools\'+$tool))) -eq $audioManifest.tools.$tool.sha256) "installed audio tool $tool"
  }
  Check ((Digest (Join-Path $installed 'audio-tools\source\ffmpeg-9.0.2.tar.xz')) -eq $audioManifest.sourceSha256) 'installed matching audio source'
  Run-Player (Join-Path $installed 'EastwindAcademy.exe') 'installed'
  Phase 'uninstall'
  Uninstall $installed
  Check (-not (Test-Path (Join-Path $installed 'audio-tools'))) 'uninstall removed owned audio component'
  Check (Test-Path $canary) 'silent uninstall retained user data by default'
  Phase 'reinstall'
  Run-Installer (Join-Path $inputRoot 'latest-setup.exe') $installed
  Run-Player (Join-Path $installed 'EastwindAcademy.exe') 'reinstalled'
  Check (Test-Path $canary) 'reinstallation preserved user data'
  Uninstall $installed
  Check (Test-Path $canary) 'second uninstall retained user data'
  Phase 'backend-tools'
  $toolsRoot='C:\EastwindTools'
  New-Item $toolsRoot -ItemType Directory -Force | Out-Null
  Expand-Archive (Join-Path $inputRoot 'node.zip') $toolsRoot -Force
  $nodeDir=Join-Path $toolsRoot 'node-v24.20.0-win-x64'
  $node=Join-Path $nodeDir 'node.exe'
  Copy-Item (Join-Path $inputRoot 'pnpm') (Join-Path $toolsRoot 'pnpm') -Recurse
  Copy-Item (Join-Path $inputRoot 'store') (Join-Path $toolsRoot 'store') -Recurse
  Copy-Item (Join-Path $inputRoot 'ffmpeg') (Join-Path $toolsRoot 'ffmpeg') -Recurse
  $pnpm=Join-Path $toolsRoot 'pnpm\bin\pnpm.mjs'
  [IO.File]::WriteAllText((Join-Path $nodeDir 'pnpm.cmd'),('@echo off'+[Environment]::NewLine+'"'+$node+'" "'+$pnpm+'" %*'+[Environment]::NewLine))
  $env:Path="$nodeDir;$toolsRoot\ffmpeg;C:\Windows\System32;C:\Windows"
  $env:CI='true'; $env:NODE_ENV='test'; $env:LOG_LEVEL='silent'
  $env:ASR_URL='';$env:ASR_KEY='';$env:LLM_URL='';$env:LLM_KEY=''
  $project='C:\EastwindBackend'
  Expand-Archive (Join-Path $inputRoot 'source.zip') $project -Force
  Set-Location $project
  Phase 'backend-install-offline'
  & $node $pnpm install --offline --frozen-lockfile --store-dir (Join-Path $toolsRoot 'store') *> (Join-Path $outputRoot 'backend-install.log')
  Check ($LASTEXITCODE -eq 0) 'fresh offline pnpm install'
  $sqliteBuilds=@(Get-ChildItem node_modules\.pnpm -Filter better-sqlite3* | ForEach-Object { Join-Path $_.FullName 'node_modules\better-sqlite3\build' } | Where-Object {Test-Path $_})
  Check ($sqliteBuilds.Count -eq 0) 'SQLite uses packaged binary without local compiler output'
  Check (-not (Test-Path 'C:\Program Files\Microsoft Visual Studio') -and -not (Get-Command cl,gcc,make -ErrorAction SilentlyContinue)) 'no added C/C++ build chain'
  Phase 'backend-verify'
  & $node $pnpm verify *> (Join-Path $outputRoot 'backend-verify.log')
  Check ($LASTEXITCODE -eq 0) 'typecheck, codegen, tests, build and independent dist health'
  Phase 'backend-migrate-restore'
  $env:DATA_DIR='C:\EastwindBackendData';$env:DATABASE_PATH='C:\EastwindBackendData\acceptance.sqlite'
  & $node server/dist/db/migrate.js *> (Join-Path $outputRoot 'backend-migrate.log')
  Check ($LASTEXITCODE -eq 0) 'migration CLI'
  & $node (Join-Path $inputRoot 'backup-restore.cjs') $project $outputRoot *> (Join-Path $outputRoot 'backend-restore.log')
  Check ($LASTEXITCODE -eq 0) 'real backup and restore preserved balance 777 and migration 3'
  $report.status='passed';$report.phase='complete'
} catch {
  $report.status='failed';$report.error=$_.Exception.Message;$report.stack=$_.ScriptStackTrace
} finally {
  $report.completedAt=(Get-Date).ToUniversalTime().ToString('o')
  Save-Report
  # Leave the guest open for inspection. This script never calls host/guest shutdown.
}
