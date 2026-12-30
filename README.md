# PocketPilot

**Your laptop. In your pocket.** Control agent-owned PowerShell and CMD sessions from a Flutter Android app over a private Tailscale network. Windows does the work. Closing the phone app leaves the shells running.

**[Download Android APK (ARM64)](https://github.com/RAHULDHEVADE/PocketPilot/releases/latest/download/PocketPilot-arm64.apk)** · [Install and pair](#first-installation) · [Security](docs/SECURITY.md) · [Troubleshooting](docs/TROUBLESHOOTING.md)

| Laptop | Phone | Private connection |
|---|---|---|
| Windows 11 x64, Node.js 24.14+ (24.x) | Android ARM64 | Tailscale Serve over HTTPS |

> [!WARNING]
> Pairing gives the phone an interactive shell with your Windows account's privileges. Run PocketPilot as a standard user. Only pair devices you trust. Keep Tailscale Funnel disabled.

## Use your paired phone

1. Leave the laptop awake with Tailscale running and the PocketPilot console open.
2. Open **PocketPilot** and choose **Sessions**. Create a PowerShell session. Select its name to open the terminal.
3. Start a CLI such as `codex` inside that terminal. Use the extra key rows for Tab, arrows, Escape, Ctrl+C and function keys.
4. Return to the dashboard or disconnect. Open the same session again to review buffered output and reply to any pending prompt.
5. Close the session only when you intend to end its process.

If Codex shows **New activity** while PocketPilot says **Live**, tap **PgDn** on the second key row until you reach the latest page. Use **PgUp** to review earlier pages. The down arrow in the top bar refreshes PocketPilot's own view without typing anything into the shell.

On a slow connection, tap **Draft** to type locally. **Send text** inserts the whole line into the terminal. Check the prompt, then press **↵** to submit it. Use Draft only where the program expects text, and keep passwords out of it. Direct typing remains available for interactive prompts and shortcuts. The **ms** indicator shows the latest app ping to the agent.

For faster history downloads, update both the app and agent. Build the new agent with `npm run build` and start it after your running tasks have finished. Restarting the agent ends its terminals. The updated app can also connect to an older agent.

To start work at the laptop, type `devices` in the agent console, then `use <device-id>`, `open powershell Work`, and `attach <session-id>`. Run your CLI and press **Ctrl+]** to return to the local manager. Pull down to refresh the dashboard on the phone. Both interfaces control the same process.

An unrelated terminal already open in Windows Terminal or VS Code cannot be imported. Start that task inside PocketPilot first. Restarting the agent loses its running processes. The history identifies interrupted sessions.

## First installation

Install [Git](https://git-scm.com/downloads/win) and [Node.js 24](https://nodejs.org/en/download) on Windows. Install [Tailscale](https://tailscale.com/download) on both devices and sign in to the same tailnet. You only need Flutter and the Android SDK if you want to build the APK yourself.

### 1. Install and start the Windows agent

In PowerShell, use a short path for the checkout to avoid Windows path length problems.

```powershell
git clone https://github.com/RAHULDHEVADE/PocketPilot.git
Set-Location PocketPilot
npm ci --prefix services/windows-agent
npm run build
.\scripts\Start-Agent.ps1
```

Leave the console running. To work in a different project, see the [workspace and startup options](docs/SETUP.md#windows).

### 2. Install the Android app

Open the [latest release](https://github.com/RAHULDHEVADE/PocketPilot/releases/latest) on your ARM64 Android phone. Download **PocketPilot-arm64.apk** and open the file to install it. The release includes its SHA-256 checksum. You can also [build the APK yourself](docs/SETUP.md#android-build). Android requires the same signing key for in-place upgrades.

### 3. Pair over your private network

The agent listens on `127.0.0.1:7722`. In another terminal, check existing routes. Run the last command only if the HTTPS root on port 443 is free and Funnel is disabled.

```powershell
tailscale serve status
tailscale funnel status
tailscale serve --bg 7722
```

Enter the exact HTTPS origin from Serve on the phone. Type `pair` in the agent console, enter the generated one-time code privately on the phone, and choose **Pair and connect**.

**Try it** — Open a PowerShell session, run `$PID`, disconnect, and reopen the same session. The process ID should stay the same while the laptop is awake and the agent is running. After a laptop restart, start the agent again or enable [optional sign-in startup](docs/SETUP.md#windows). The phone saves its pairing.

## Project map

| Location | Contents |
|---|---|
| [services/windows-agent](services/windows-agent) | Strict TypeScript agent, ConPTY, device pairing, SQLite, WebSocket and tests |
| [apps/mobile](apps/mobile) | Android Flutter UI, terminal emulator, Android secure storage and native notifications |
| [packages/protocol](packages/protocol) | Wire format and message types |
| [scripts](scripts) | Manual launch, local release signing and optional login startup |
| [docs](docs) | [Architecture](docs/ARCHITECTURE.md), [protocol](docs/PROTOCOL.md), [setup](docs/SETUP.md), [security](docs/SECURITY.md), [testing](docs/TESTING.md) and [troubleshooting](docs/TROUBLESHOOTING.md) |

No PocketPilot cloud backend, public port forwarding, paid API key or paid notification service is required. The local agent and test clients can work independently of any cloud backend. Remote access uses the [Tailscale Personal plan](https://tailscale.com/pricing?plan=personal), subject to its eligibility and service limits. Any separate CLI you choose has its own requirements and terms.

## License

PocketPilot is available under the [MIT License](LICENSE). Dependencies retain their respective licenses.
