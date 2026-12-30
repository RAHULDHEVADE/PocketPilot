# PocketPilot

**Your laptop. In your pocket.** Start a PowerShell or CMD session on Windows, follow its output on Android, and reply to interactive tools like Codex from your phone. The shell keeps running when your phone disconnects, as long as the laptop stays awake and the agent stays open.

**[Download Android APK (ARM64)](https://github.com/RAHULDHEVADE/PocketPilot/releases/latest/download/PocketPilot-arm64.apk)** · [First installation](#first-installation) · [Tailscale Serve](#4-set-up-tailscale-serve) · [Get your address and pairing code](#5-pair-the-phone) · [Daily use](#daily-use) · [Use Codex](#use-codex) · [Troubleshooting](#troubleshooting)

> [!WARNING]
> A paired phone can run commands with your Windows account’s privileges. Run the agent as a standard user, pair only a phone you trust, and keep public access disabled. The workspace folder sets the starting directory. It does not restrict what a shell can access.

## How the connection works

| Component | What it does |
|---|---|
| **Tailscale** on both devices | Creates a private network called a *tailnet*. The phone can use mobile data while the laptop stays on Wi-Fi. |
| **Tailscale Serve** on Windows | Gives the laptop a private HTTPS address and forwards requests to the agent on `127.0.0.1:7722`. |
| **PocketPilot agent** on Windows | Runs your shells, generates pairing codes and keeps sessions alive. |
| **PocketPilot app** on Android | Saves the laptop address and device credential, displays output and sends your input. |

**Do I have to pair every time?** No. Tailscale sign-in connects your devices to the network. PocketPilot pairing separately authorizes the phone to use the terminal. After pairing, you normally just open the app. No USB cable, public IP address or router port forwarding is required.

<details>
<summary><strong>Hinglish mein quick guide</strong></summary>

1. Laptop aur phone par **Tailscale** install karo. Dono par same Google account se login karo. Phone par VPN permission allow karo. Dono devices Tailscale mein dikhne chahiye.
2. Neeche diye Windows setup commands se PocketPilot agent start karo. Jis window mein `PocketPilot>` dikhe, use khula rakho.
3. **Tailscale address** ke liye doosri PowerShell window mein [private HTTPS setup](#4-set-up-tailscale-serve) karo. `tailscale serve status` chalao. Pehli line se sirf apna `https://…ts.net` address phone mein daalo.
4. **One-time pairing code** ke liye pehli window mein `PocketPilot>` ke saamne `pair` likhkar Enter dabao. Expiry time ke neeche jo 32 characters dikhen, unhe bilkul waise hi phone mein daalo. Code 5 minute ke andar sirf ek baar chalega. **Device name** khud rakho, jaise `My Android`. Phir **Pair and connect** dabao. [Example dekho](#5-pair-the-phone).
5. **Sessions → Create → PowerShell** se session banao. Uska naam tap karo aur usi terminal mein `codex` chalao. Baad mein wapas aane ke liye wahi session kholo. **Close session** dabane se process band ho jaata hai.
6. Laptop restart hua toh agent dobara start karo. Pairing save rehti hai, lekin purana running process wapas nahi aata. Sirf phone disconnect hua tha toh wahi session chal raha hoga.

Phone connect karne ke liye kisi se ID maangne ki zaroorat nahi hai. [Device ID aur session ID](#find-your-device-id-and-session-id) laptop se terminal manage karne ke liye hain. Phone par bas session ka naam tap karo.

</details>

## First installation

### 1. Install the tools

| Device | What to install |
|---|---|
| Windows 11 x64 | [Git for Windows](https://git-scm.com/downloads/win), [Node.js 24](https://nodejs.org/en/download) with npm **(24.14 or newer in the 24.x series)** and [Tailscale for Windows](https://tailscale.com/docs/install/windows) |
| ARM64 Android phone | [Tailscale for Android](https://tailscale.com/docs/install/android) and the [PocketPilot APK](https://github.com/RAHULDHEVADE/PocketPilot/releases/latest) |

On Android, open the release page, expand **Assets**, download **PocketPilot-arm64.apk** and open it to install. If Android asks for permission, allow installs from that source only if you trust the download. You can turn that permission off afterward. Keep [Play Protect](https://support.google.com/android/answer/9457058?hl=en) enabled. The release includes the APK’s SHA-256 checksum.

The prebuilt APK needs no Flutter SDK, Android Studio or USB debugging. If you prefer to compile it, follow [Build the Android app](docs/SETUP.md#android-build).

### 2. Connect both devices to Tailscale

1. **Windows** — Open Tailscale. Click the tray icon near the clock. If it is hidden, click **^** to see more icons. Choose **Log in** and complete sign-in in the browser. Use the same tray menu if no sign-in window appeared during installation.
2. **Android** — Open Tailscale, tap **Get Started**, allow the VPN connection and sign in. For a personal setup, choose the **same sign-in provider and account** as Windows. For example, use the same Gmail address on both.
3. Turn on the connection in Tailscale. Check that both the laptop and the phone appear in the same tailnet in the app or on the [Machines page](https://login.tailscale.com/admin/machines). Leave **Exit node** set to **None** unless you already use one for another purpose.
4. Open **PowerShell** again after installing the tools and check the installed tools and network.

```powershell
git --version
node --version
npm.cmd --version
tailscale version
tailscale status
```

Find the phone’s machine name in the status output. If it is called `my-phone`, test it with `tailscale ping my-phone`. Replace `my-phone` with the name you actually see. A reply confirms the devices can reach each other. If the phone lists only itself, check the laptop’s sign-in and selected tailnet first.

For eligible personal use, the [Tailscale Personal plan](https://tailscale.com/pricing?plan=personal) covers this two-device setup for free. PocketPilot needs no paid backend. Any CLI or AI service you run has its own terms.

### 3. Start the Windows agent

**Window A** — Open PowerShell as your regular Windows user and run these commands once. They create a `PocketPilot` folder under your Windows home directory.

```powershell
Set-Location $HOME
git clone https://github.com/RAHULDHEVADE/PocketPilot.git
Set-Location .\PocketPilot
npm.cmd ci --prefix services/windows-agent
npm.cmd run build
.\scripts\Start-Agent.ps1
```

Look for `PocketPilot listening on 127.0.0.1:7722/ws` and the `PocketPilot>` prompt. **Leave this window open.** It now accepts agent commands such as `pair`, `devices` and `status`. Use another PowerShell window for the next step.

<details>
<summary>Choose a different working folder or start without a PowerShell script</summary>

The default folder is the PocketPilot repository. To start in an existing project, use the following command **instead of** the last line above. Replace the example path with your own.

```powershell
.\scripts\Start-Agent.ps1 -Workspace 'C:\Projects\MyApp'
```

If Windows blocks PowerShell scripts, you can start the compiled agent directly from the repository folder without changing your execution policy.

```powershell
$env:POCKETPILOT_ROOT = (Get-Location).Path
node.exe .\services\windows-agent\dist\src\index.js
```

Run only one agent at a time.

</details>

### 4. Set up Tailscale Serve

**Window B** — Open a second PowerShell window. Check the agent and existing Tailscale routes first.

```powershell
Invoke-RestMethod http://127.0.0.1:7722/health
tailscale serve status
tailscale funnel status
```

The health check should show `ok` and `PocketPilot`. If it fails, fix Window A first.

- If there is no existing configuration for HTTPS port 443, run the commands below.
- If you already see a **tailnet only** route to `http://127.0.0.1:7722`, keep it and skip to the phone check.
- If another service uses that root, or you see a public Funnel route for it, stop here. Do not overwrite it or reset all Tailscale routes. PocketPilot expects its own private HTTPS root.

> [!NOTE]
> The certificate can make your machine’s DNS name visible in public certificate logs. Choose a non-sensitive machine name before enabling HTTPS. Access to the service stays private with Serve. [Learn about certificate transparency](https://tailscale.com/docs/how-to/set-up-https-certificates).

On a shared tailnet, [restrict access](https://tailscale.com/docs/features/access-control) to the devices you trust before sharing the agent.

```powershell
tailscale serve --bg 7722
tailscale serve status
```

**If Tailscale asks for approval**

1. Open the link printed in Window B. Enable **Serve** and **HTTPS**. Leave **Funnel** off.
2. If HTTPS is unavailable, open [Admin console → DNS](https://login.tailscale.com/admin/dns). Enable **MagicDNS**, then select **Enable HTTPS** under **HTTPS Certificates**. You may need your tailnet administrator’s help.
3. Check `tailscale serve status` again. If the route is still missing and port 443 is free, rerun `tailscale serve --bg 7722`. [Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) manages the certificate.

#### Which address goes on the phone?

Your laptop’s `tailscale serve status` output should look like this example.

```text
https://laptop.example.ts.net (tailnet only)
|-- / proxy http://127.0.0.1:7722
```

Use your own hostname in place of `laptop.example.ts.net`.

| Where | What to enter |
|---|---|
| Android browser, for a one-time test | `https://laptop.example.ts.net/health` |
| PocketPilot’s **Tailscale address** field | `https://laptop.example.ts.net` |

With Tailscale connected on the phone, open the **browser test** address. Look for `{"status":"ok","service":"PocketPilot"}`. This confirms the phone can reach the laptop before you pair.

Copy just the HTTPS address into PocketPilot. Leave out `(tailnet only)`, `/health`, `/ws` and `:7722`. The app builds the WebSocket path itself. A `100.x.x.x` address, the Tailscale admin link and `localhost` will not work in this field.

### 5. Pair the phone

**Where do I get my address and unique code?** Both come from your own laptop. You can get them yourself without contacting the project author. Open PocketPilot on Android and have the pairing screen ready.

| Field on your phone | Where to get it |
|---|---|
| **TAILSCALE ADDRESS** | In **Window B** (regular PowerShell), run `tailscale serve status`. Take just the `https://…ts.net` address from the first line of the route for port 7722. If it is missing, [finish Step 4](#4-set-up-tailscale-serve). |
| **ONE-TIME PAIRING CODE** | In **Window A** (the [agent console from Step 3](#3-start-the-windows-agent)), type `pair` at `PocketPilot>` and press Enter. The agent prints a fresh code on the line below the expiry time. |
| **DEVICE NAME** | Choose a label you will recognize on the laptop, such as `My Android`. No phone serial number or Tailscale ID is needed. |

**Example of Window A** — Type only `pair`. The code below is made up. Use the one on your own screen.

```text
PocketPilot> pair
Pairing code (single use, expires 4:35:00 PM):
DemoOnly_aB3d-1234567890_XyZ7890
```

1. Enter **only the last line** in the code field. Copy all **32 characters** exactly, including uppercase letters, lowercase letters, `-` and `_`. Keep the code private.
2. Tap **Pair and connect** within **five minutes**. Each code works once. If it expires before you finish, run `pair` again.
3. Look for **Connected securely** on the phone. Type `devices` at `PocketPilot>` to check that the name you chose appears as `active`.

**Next time**, open the app and tap **Connect to laptop** if needed. PocketPilot saves the address and a device credential in Android secure storage. Pairing again creates a new device ID, so use the saved connection to get back to your existing sessions. For a second phone, generate a separate code.

### 6. Check that a session survives disconnection

1. Tap **Sessions → Create**. Name the session `Work`, select **PowerShell**, leave **Working directory** blank and tap **Create**.
2. Tap **Work** to open it. Run these two commands **inside the phone terminal**.

   ```powershell
   46 + 27
   $PID
   ```

3. Expect `73` followed by a process ID. Note the ID. Go back to **Overview**, tap the **Disconnect** icon, then **Connect to laptop**.
4. Open the same **Work** session and run `$PID` again. If the ID matches, you are back in the original process. For an away-from-home check, turn off Wi-Fi on the phone, keep Tailscale connected over mobile data and repeat the test.

## Daily use

**After restarting Windows**, sign in, make sure Tailscale is connected, then run the following in PowerShell if the agent is not already open.

```powershell
Set-Location "$HOME\PocketPilot"
.\scripts\Start-Agent.ps1
```

On Android, connect Tailscale and open PocketPilot. If it does not connect automatically, tap **Connect to laptop**. You can enable **Settings → Automatic reconnect**. [Serve started with `--bg`](https://tailscale.com/docs/reference/tailscale-cli/serve#effects-of-rebooting-and-restarting) normally resumes after a reboot.

| What happened? | What to do |
|---|---|
| Phone locked, rebooted or changed networks | Reconnect and select the existing running session. |
| Laptop is asleep | Wake it and check Tailscale. Keep the laptop awake and ventilated while you need remote access. |
| Laptop rebooted or agent stopped | Start the agent and create a new shell. Pairing normally survives. A stopped process cannot be restored. |
| You want to leave a task running | Go back or choose **Detach terminal**. **Close session** ends the process. |

### Optional automatic startup

From the repository folder, run `.\scripts\Startup.ps1` once. This opens a visible agent console when **your Windows user signs in**. Keep the repository in place. The shortcut uses the default workspace. To remove the shortcut, run `.\scripts\Startup.ps1 -Remove`.

## Use Codex

**Start on the phone** — Open a PocketPilot PowerShell session, navigate to your project and run `codex`. The CLI must already be installed and available on the laptop. Complete its sign-in and project trust prompts yourself.

**Start on the laptop** — Use the local agent console so the phone can attach to the same shell. An ordinary Windows Terminal or VS Code shell started outside PocketPilot cannot be imported.

| At `PocketPilot>` | What happens |
|---|---|
| `devices` | Find the active phone’s ID. |
| `use DEVICE_ID` | Select that phone as the owner. Replace `DEVICE_ID` with its actual ID. |
| `open powershell Work` | Create a PowerShell process. For CMD, use `open cmd Work`. |
| `sessions` | Find the session ID for `Work`. |
| `attach SESSION_ID` | Replace `SESSION_ID` with that ID to enter the running shell. |

Run `codex` **inside the attached shell**. Press **Ctrl+]** to return to the agent console without stopping Codex. On the phone, pull down on **Overview** to refresh, then tap **Work**. Both devices control the same process.

### Find your device ID and session ID

These IDs are for commands in **Window A**. On Android, simply tap the session name. The examples below use fictional IDs. In each list, copy everything **before the first vertical bar** on the matching row, including the hyphens.

**Device ID** — After pairing, type `devices`. Find your phone by the name you entered in Step 5. Use its ID after `use` to select the owner of the sessions.

```text
PocketPilot> devices
11111111-1111-4111-8111-111111111111 | My Android | active | last seen 1/1/2026, 4:31:00 PM
PocketPilot> use 11111111-1111-4111-8111-111111111111
```

If you see `No paired devices.`, [pair your phone first](#5-pair-the-phone). The `active` label means the device still has permission, even if it is currently offline.

**Session ID** — Type `sessions` after selecting the phone. Find the `running` row for your terminal and use its ID after `attach`. If the list is empty, create a session on the phone or type `open powershell Work`, then run `sessions` again.

```text
PocketPilot> sessions
22222222-2222-4222-8222-222222222222 | running | powershell | Work
PocketPilot> attach 22222222-2222-4222-8222-222222222222
```

The shorter number printed by `$PID` in Step 6 identifies the Windows process. Only the full session ID works with `attach`.

### Typing and catching up

- **Draft → Send text** lets you type locally and send one line at once. Check the prompt, then press **↵** to submit. Avoid passwords in Draft. The **ms** number shows the latest app ping to the agent.
- **PgUp / PgDn** scroll through Codex history. If Codex says **New activity** or **Back to bottom**, tap **PgDn** until you see the latest page.
- **Down arrow in the top bar** jumps to live terminal output and requests a redraw. It sends no keystrokes to Codex. Older lines outside the replay buffer cannot be recovered.

## Troubleshooting

| Symptom | First check |
|---|---|
| Tailscale sign-in did not appear | Open the tray icon near the Windows clock and choose **Log in**. |
| Phone cannot open the HTTPS health page | Check both devices in `tailscale status`, then check `tailscale serve status` in Window B. Verify the exact hostname and tailnet access to port 443. |
| Phone shows HTTP 502 | Check Window A and rerun the local health check. Serve needs a running agent. |
| Browser works but the app rejects the address | Remove `/health` and any port. Use only `https://machine.tailnet.ts.net` with your real hostname. |
| PowerShell says `pair` is not recognized | Switch to the [agent window](#3-start-the-windows-agent) showing `PocketPilot>`. If you attached to a shell there, press **Ctrl+]** to return to the prompt. |
| Code expired or was already used | Type `pair` again at `PocketPilot>`. Enter the new code on the phone. |
| A running session is missing | Check which phone owns it. Pairing again creates a new device identity. Use `devices`, `use DEVICE_ID` and `sessions` to check the original owner. |
| Agent reports that the port is in use | Check whether the agent is already running before starting another copy. |

**Lost phone?** At `PocketPilot>`, use `devices` and `revoke DEVICE_ID`. Remove the phone from Tailscale too. **Forget this device** on Android only clears local credentials. See [Security and recovery](docs/SECURITY.md).

## Update or stop PocketPilot

Finish your tasks before typing `stop` at `PocketPilot>`. Stopping the agent ends its shells. The Serve route stays configured independently. If retiring the installation, [remove the dedicated route](docs/SETUP.md#private-network).

To update the Windows agent after stopping it, run these commands in PowerShell.

```powershell
Set-Location "$HOME\PocketPilot"
git pull --ff-only
npm.cmd ci --prefix services/windows-agent
npm.cmd run build
.\scripts\Start-Agent.ps1
```

On Android, install the [latest APK](https://github.com/RAHULDHEVADE/PocketPilot/releases/latest) over the previous release. In-place updates require the same signing key. If you built the original APK yourself, use your original local key for updates.

## Project map

| Location | Contents |
|---|---|
| [services/windows-agent](services/windows-agent) | Strict TypeScript agent, ConPTY, device pairing, SQLite, WebSocket and tests |
| [apps/mobile](apps/mobile) | Android Flutter UI, terminal emulator, Android secure storage and native notifications |
| [packages/protocol](packages/protocol) | Wire format and message types |
| [scripts](scripts) | Manual launch, local release signing and optional login startup |
| [docs](docs) | [Architecture](docs/ARCHITECTURE.md), [protocol](docs/PROTOCOL.md), [setup](docs/SETUP.md), [security](docs/SECURITY.md), [testing](docs/TESTING.md) and [troubleshooting](docs/TROUBLESHOOTING.md) |

## License

PocketPilot is available under the [MIT License](LICENSE). Dependencies retain their respective licenses.
