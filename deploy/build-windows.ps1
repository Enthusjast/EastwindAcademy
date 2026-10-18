param([Parameter(Mandatory=$true)][string]$Godot,[Parameter(Mandatory=$true)][string]$Makensis,[string]$AudioTools)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Set-Location $root
pnpm verify
if ($LASTEXITCODE -ne 0) { throw 'Backend verification failed' }
New-Item artifacts/windows -ItemType Directory -Force | Out-Null
if (-not $AudioTools) { $AudioTools = Join-Path $root 'artifacts\windows\audio-tools' }
node tools/stage-audio-tools.ts $AudioTools (Join-Path $root 'artifacts\windows\audio-tools')
if ($LASTEXITCODE -ne 0) { throw 'Pinned audio tools or corresponding sources are missing/invalid' }
& $Godot --headless --path godot --editor --import --quit
if ($LASTEXITCODE -ne 0) { throw 'Godot import failed' }
& $Godot --headless --path godot --export-release 'Windows Desktop' ../artifacts/windows/EastwindAcademy.exe
if ($LASTEXITCODE -ne 0) { throw 'Godot export failed' }
Copy-Item deploy/player-readme.txt artifacts/windows/README.txt
Copy-Item docs/THIRD-PARTY.txt artifacts/windows/THIRD-PARTY.txt
Compress-Archive -Path artifacts/windows/* -DestinationPath artifacts/EastwindAcademy-0.1.0-windows.zip -Force
& $Makensis "/DDIST_DIR=$root\artifacts\windows" "/DOUTPUT_FILE=$root\artifacts\EastwindAcademy-0.1.0-setup.exe" deploy/installer.nsi
if ($LASTEXITCODE -ne 0) { throw 'Installer build failed' }
Get-FileHash artifacts/EastwindAcademy-0.1.0* -Algorithm SHA256 | Format-Table
