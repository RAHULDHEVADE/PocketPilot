[CmdletBinding()]
param([string]$Workspace)
$ErrorActionPreference = 'Stop'
if (!$Workspace) { $Workspace = Join-Path $PSScriptRoot '..' }
$root = (Resolve-Path -LiteralPath $Workspace).Path
$agent = Join-Path $PSScriptRoot '..\services\windows-agent'
if (!(Test-Path -LiteralPath (Join-Path $agent 'dist\src\index.js'))) {throw 'Run npm run build in PocketPilot first.'}
$env:POCKETPILOT_ROOT = $root
$ts = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
if (Test-Path -LiteralPath $ts) {
    $state = & $ts status --json | ConvertFrom-Json
    if ($state.BackendState -eq 'Running') {
        Write-Host ('Laptop address for the phone (requires Serve): https://' + $state.Self.DNSName.TrimEnd('.')) -ForegroundColor Cyan
    }
}
Write-Host 'Type pair to generate a one-time code. Type stop before closing this console.'
& node.exe (Join-Path $agent 'dist\src\index.js')
if ($LASTEXITCODE) {throw 'Agent stopped with an error. Check the port and local database.'}
