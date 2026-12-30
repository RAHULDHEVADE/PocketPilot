# Installation and daily use

## Windows

Use Windows 11 x64, Node.js 24.14 or later within the 24.x line, npm and PowerShell. The locked node-pty dependency includes Windows binaries. Build from the repository root.

```powershell
npm ci --prefix services/windows-agent
npm run build
.\scripts\Start-Agent.ps1 -Workspace 'C:\path\to\your\project'
```

Choose an existing directory. Omitting the argument selects the PocketPilot repository. Relative working directories in the Android app resolve under this root. Spaces in directory names are supported. Alternatively set `POCKETPILOT_ROOT` to an absolute path before `npm start`. The default when starting through npm is the service directory. Check the printed address and root at startup.

| Variable | Default and accepted values |
|---|---|
| POCKETPILOT_PORT | 7722, an integer from 1024 to 65535. Update the target of Serve after a change. |
| POCKETPILOT_ROOT | Optional absolute directory when starting directly |
| POCKETPILOT_LANG | Optional locale such as en_US.UTF-8 |
| POCKETPILOT_TERM | Optional xterm, xterm-256color or vt100 |
| POCKETPILOT_COLORTERM | Optional truecolor or 24bit |

The foreground console can be minimized. Type `status` to view agent and session counts. Type `stop` for a graceful shutdown. Stopping, signing out of Windows, rebooting or crashing ends access to the existing PTYs. For optional automatic startup at user sign-in, run `.\scripts\Startup.ps1`. It adds one visible PowerShell shortcut to the current user's Startup folder. Remove it with `.\scripts\Startup.ps1 -Remove`. Keep the repository in place. Automatic startup is opt-in.

Windows Settings → System → Power & battery controls sleep timeouts. If you use the laptop with its lid closed, check Control Panel → Power Options → Choose what closing the lid does. Only use an awake configuration where the laptop is safely ventilated. A sleeping or powered-off laptop cannot serve sessions. Lock Windows before leaving.

## Private network

1. Install [Tailscale](https://tailscale.com/download) on Windows and Android. Sign in on the same personal tailnet. Confirm both devices in `tailscale status` and test `tailscale ping <phone-hostname>`.
2. Verify `Invoke-RestMethod http://127.0.0.1:7722/health`. It returns an OK status and PocketPilot service name.
3. Review `tailscale serve status` and `tailscale funnel status`. Use a free HTTPS root on 443. Do not overwrite existing services or enable public Funnel.
4. Run `tailscale serve --bg 7722`. Follow Tailscale's HTTPS enablement prompt if needed. The URL should end in `.ts.net` and the proxy should target the local HTTP listener. See [Serve](https://tailscale.com/docs/features/tailscale-serve) and [certificate transparency](https://tailscale.com/kb/1153/enabling-https).
5. Enter the exact supplied HTTPS origin in PocketPilot. Do not add a port, /ws path, IP address or query string. The app derives the secure socket address.
6. Type `pair` in the agent console. Enter the code within five minutes, choose a recognizable device name and tap **Pair and connect**. The app keeps the returned token in Android secure storage. Do not send codes to another person.
7. Review `devices` and `status`. To disable this dedicated proxy, verify the current route first, then use `tailscale serve --https=443 off`. Serve configured with --bg persists independently of the console.

## Android build

Use Flutter 3.50.3 / Dart 3.14.3 or a compatible SDK, Android SDK 36, JDK 17 for Gradle and a JDK keytool on PATH. Run `flutter doctor -v`. Restore packages in apps/mobile with `flutter pub get`.

```powershell
.\scripts\Build-Android.ps1
adb -d install -r .\artifacts\PocketPilot-arm64.apk
```

The release targets 64-bit ARM Android phones. The script generates a local PKCS12 signing key once, under %LOCALAPPDATA%\PocketPilot\Signing. Windows DPAPI protects its password for this Windows profile. Back up the key and password securely before moving profiles. Losing them can prevent in-place upgrades. Never put either in Git. USB debugging is only needed to deploy or test via adb. It can be disabled for normal use.

## Local console

| Command | Effect |
|---|---|
| pair | Generate a short-lived pairing credential |
| devices | Display paired devices and revocation state |
| use DEVICE_ID | Select a local session owner |
| open powershell NAME [relative path] | Create a PowerShell PTY for that owner. Use a one-word name. |
| open cmd NAME [relative path] | Create an independent CMD PTY |
| sessions | List selected owner's sessions |
| attach SESSION_ID | Interact with that PTY from Windows |
| Ctrl+] | Detach the local keyboard and leave the session running |
| close SESSION_ID | Terminate the selected session |
| revoke DEVICE_ID | Revoke the token and disconnect that device |
| status / help / stop | Inspect the agent, view commands or stop it |

The Android session manager can rename a session to a longer name. To start Codex, attach to a managed shell in your intended project and run its installed CLI. Complete any CLI sign-in or trust prompts yourself. No model is bundled with PocketPilot.
