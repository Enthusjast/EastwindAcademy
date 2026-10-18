param([Parameter(Mandatory=$true)][string]$Directory)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath($Directory)
$config=Join-Path $root 'acceptance.wsb'
$manifestPath=Join-Path $root 'inputs\manifest.json'
if (-not (Test-Path $config -PathType Leaf) -or -not (Test-Path $manifestPath -PathType Leaf)) {
  throw 'Sandbox preparation is incomplete; wait for prepare.py to finish before launching'
}
$manifest=Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
foreach($payload in $manifest.payloadSha256.PSObject.Properties) {
  $file=Join-Path $root ('inputs\'+$payload.Name)
  if ((Get-FileHash $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $payload.Value) { throw "Sandbox input checksum differs: $($payload.Name)" }
}
$parseErrors=$null;$tokens=$null
[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'inputs\verify-sandbox.ps1'),[ref]$tokens,[ref]$parseErrors) | Out-Null
if($parseErrors.Count){ throw ($parseErrors | Out-String) }
[xml]$settings=Get-Content $config -Raw -Encoding UTF8
if($settings.Configuration.Networking -ne 'Disable' -or $settings.Configuration.AudioInput -ne 'Disable' -or $settings.Configuration.ClipboardRedirection -ne 'Disable') { throw 'Unexpected sandbox redirection/network configuration' }
$mappings=@($settings.Configuration.MappedFolders.MappedFolder)
if($mappings.Count -ne 2){ throw 'Exactly two sandbox mappings are required' }
foreach($mapping in $mappings) {
  $expected=if($mapping.SandboxFolder -eq 'C:\EastwindInput'){'inputs'}elseif($mapping.SandboxFolder -eq 'C:\EastwindOutput'){'outputs'}else{throw 'Unexpected sandbox target'}
  if([IO.Path]::GetFullPath($mapping.HostFolder) -ne (Join-Path $root $expected)) {throw 'Mapping escapes this verification directory'}
  if(($expected -eq 'inputs' -and $mapping.ReadOnly -ne 'true') -or ($expected -eq 'outputs' -and $mapping.ReadOnly -ne 'false')) {throw 'Unexpected mapping permissions'}
}
if(@(Get-Process -Name WindowsSandbox,WindowsSandboxClient,WindowsSandboxRemoteSession,WindowsSandboxServer -ErrorAction SilentlyContinue).Count){ throw 'Another sandbox is running; leave that instance untouched' }
$process=Start-Process "$env:WINDIR\System32\WindowsSandbox.exe" -ArgumentList ('"'+$config+'"') -PassThru
$record=[ordered]@{jobId=$manifest.jobId;buildCommit=$manifest.buildCommit;launcherPid=$process.Id;startedAt=(Get-Date).ToUniversalTime().ToString('o');config=$config}
$record | ConvertTo-Json | Set-Content (Join-Path $root 'launcher.json') -Encoding UTF8
$record | ConvertTo-Json -Compress
