[CmdletBinding()]
param([switch]$Remove)
$ErrorActionPreference='Stop'
$folder=[Environment]::GetFolderPath('Startup')
$target=Join-Path $folder 'PocketPilot (local agent).lnk'
$shell=New-Object -ComObject WScript.Shell
$link=$shell.CreateShortcut($target)
$script=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'Start-Agent.ps1')).Path
$arguments='-NoLogo -NoProfile -File "'+$script+'"'
if (Test-Path -LiteralPath $target) {
    if ($link.Arguments -ne $arguments) { throw 'An unrelated startup shortcut already exists.' }
    if ($Remove) { Remove-Item -LiteralPath $target; Write-Output 'Removed PocketPilot startup shortcut.' }
    return
}
if ($Remove) { return }
$link.TargetPath=Join-Path $PSHOME 'powershell.exe'
if (!(Test-Path $link.TargetPath)) {$link.TargetPath=(Get-Command powershell.exe).Source}
$link.Arguments=$arguments
$link.WorkingDirectory=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$link.Description='Open the visible PocketPilot agent console when signing in'
$link.Save()
Write-Output 'Enabled PocketPilot on sign-in for this user. Run with -Remove to undo.'
