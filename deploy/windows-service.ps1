param([Parameter(Mandatory=$true)][string]$Nssm,[Parameter(Mandatory=$true)][string]$Node,[Parameter(Mandatory=$true)][string]$ServerDirectory,[Parameter(Mandatory=$true)][string]$EnvFile)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path "$ServerDirectory\dist\server.js")) { throw 'Build server first: pnpm build' }
if (-not (Test-Path $EnvFile)) { throw 'Server environment file missing' }
& $Nssm install EastwindAcademy $Node
if ($LASTEXITCODE -ne 0) { throw 'NSSM install failed' }
& $Nssm set EastwindAcademy AppDirectory $ServerDirectory
& $Nssm set EastwindAcademy AppParameters "--env-file=`"$EnvFile`" dist/server.js"
& $Nssm set EastwindAcademy AppExit Default Restart
Write-Output 'Service installed but not started. Set a dedicated service account and data-directory permissions, then use NSSM start EastwindAcademy.'
