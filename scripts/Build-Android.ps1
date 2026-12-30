[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$mobile = Join-Path $PSScriptRoot '..\apps\mobile'
$folder = Join-Path $env:LOCALAPPDATA 'PocketPilot\Signing'
New-Item -ItemType Directory -Force -Path $folder | Out-Null
$store = Join-Path $folder 'pilot.p12'
$protected = Join-Path $folder 'password.dpapi'
if ((Test-Path $store) -ne (Test-Path $protected)) { throw 'Incomplete signing key. Restore the matching key and encrypted password.' }
Push-Location $mobile
try {
  if (!(Test-Path $store)) {
    $bytes = New-Object byte[] 36
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    $rng.Dispose()
    $env:POCKETPILOT_SIGNING_PASSWORD = [Convert]::ToBase64String($bytes)
    & keytool.exe -genkeypair -keystore $store -storetype PKCS12 -alias pocketpilot -keyalg RSA -keysize 3072 -validity 10000 -dname 'CN=PocketPilot Local Release' -storepass:env POCKETPILOT_SIGNING_PASSWORD -noprompt
    if ($LASTEXITCODE) { throw 'Unable to generate local release key.' }
    ConvertTo-SecureString $env:POCKETPILOT_SIGNING_PASSWORD -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -LiteralPath $protected
  } else {
    $secret = Get-Content -LiteralPath $protected | ConvertTo-SecureString
    $env:POCKETPILOT_SIGNING_PASSWORD = [Net.NetworkCredential]::new('', $secret).Password
  }
  $env:POCKETPILOT_KEYSTORE = $store
  & flutter.bat build apk --release --target-platform android-arm64
  if ($LASTEXITCODE) { throw 'Android release build failed.' }
  $out = Join-Path $PSScriptRoot '..\artifacts'
  New-Item -ItemType Directory -Force -Path $out | Out-Null
  Copy-Item -LiteralPath 'build\app\outputs\flutter-apk\app-release.apk' -Destination (Join-Path $out 'PocketPilot-arm64.apk')
  Get-FileHash -LiteralPath (Join-Path $out 'PocketPilot-arm64.apk')
} finally {
  Remove-Item Env:\POCKETPILOT_SIGNING_PASSWORD,Env:\POCKETPILOT_KEYSTORE -ErrorAction SilentlyContinue
  Pop-Location
}
