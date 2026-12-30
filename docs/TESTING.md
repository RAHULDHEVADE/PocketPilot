# Validation record

## 0.1.3

A clean checkout passed 21 Windows tests and 13 Flutter tests with no Flutter analysis findings. Checks include byte-preserving ANSI and Unicode replay, sequence boundaries, reopening the same emulator, rejecting control characters in drafts and sending an entire line without Enter.

After building the agent, run `node scripts/Test-Latency.cjs` on Windows for a local control measurement. It creates a temporary in-memory agent on loopback, types arithmetic into real PowerShell, times the echoed characters and result, then stops the test agent. Network delay, Android rendering and external CLI processing are excluded. Repeat several times on an idle laptop to estimate normal variation.

## 0.1.1

A fresh export of the staged source passed `npm ci --prefix services/windows-agent`, `flutter pub get` in the mobile folder and `npm run verify` from the repository root. All 20 Windows tests and 12 Flutter tests passed. Flutter analysis reported no issues.

The recovery tests use a controlled socket stream and the real terminal widget. They cover an interrupted replay, stale replies, in-flight output, duplicate suppression, a 4,096-chunk ANSI replay, scrolling back to live output and recovery without sending terminal input. These tests do not establish how every interactive CLI redraws after a resize.

## Earlier device and development checks

The following checks were run on the development laptop and USB-authorized OnePlus. The private network test used Tailscale Serve HTTPS. USB provided installation and test orchestration. There was no USB port forward for terminal traffic.

| Phase | Commands or actions | Observed result |
|---|---|---|
| Agent | npm install in services/windows-agent, npm run build, npm test | Strict TypeScript built. 20 tests passed, including real PowerShell and CMD, invalid authentication, concurrent sessions, ownership, resize, reconnect, replay, token revocation, SQLite recovery, origin checks and payload bounds. |
| Private networking | tailscale status, ping, serve status, serve --bg 7722, HTTPS GET /health | OnePlus online, private pings returned, verified HTTPS returned 200. No Funnel route configured. |
| Android | flutter pub get, flutter build apk --debug, flutter test | Debug APK built. 10 Flutter tests passed after a secure-storage widget test setup fix. |
| Physical device | services/windows-agent/tests/phone.ts and apps/mobile/integration_test/live_test.dart | The OnePlus paired, opened PowerShell, ran arithmetic, disconnected from Read-Host, reloaded secure credentials, restored the same PID and session ID, replayed output, answered the pending prompt, executed another command, checked codex --version, and closed the session. Flutter reported a pass. The agent observed the closure. |
| Reliability | Six separate node dist/tests/prompt.test.js runs | All six finished with exit code zero and checked for OS process termination. The phone harness itself previously returned Windows code 0xC0000005 after Flutter and agent assertions succeeded. Those repeats did not reproduce that runner failure. It remains unresolved. |
| Release | scripts/Build-Android.ps1, apksigner verify, adb install -r | Locally signed ARM64 APK built, v2 signature verified, installed and paired. The release opened two independent sessions on the phone. Both Windows process IDs remained live after switching. |

The final local `npm run verify` completed with exit code zero. It covered all 20 Windows tests, Flutter analysis with no findings and all 10 Flutter unit and widget tests. The separately launched physical test is excluded from that count.

## How to rerun

Run `npm run verify` from the repository root for TypeScript, Windows integration, Flutter analysis and Flutter tests. Run `npm run phone` from a Windows shell with one authorized USB Android device, Flutter and adb available and private Tailscale Serve configured. Use a dedicated test window when no active agent is using port 7722. Do not stop an agent with valuable sessions just to run this test. The test also needs Codex CLI on PATH. The harness uses a temporary SQLite database and a disposable debug-only pairing code supplied through a temporary definitions file. Keep the phone unlocked and accept any Android install prompts.

## Interactive Codex smoke check

With the agent built and codex.exe on PATH, run `node scripts/Test-Codex.cjs` from the project root. A separate loopback agent opens a temporary CMD session and starts Codex without sending a model request. In the test run, Codex CLI 0.180.0 displayed its interactive composer. A fresh socket reattached to the original PID, replayed the composer and opened the slash menu. Ctrl+D exited the CLI. CMD returned the calculated result and the session.close API ended the OS process. Windows temporarily retained the empty test directory. A prior attempt to observe a natural CMD exit after running Codex timed out. The passing test uses explicit session closure. This check is separate from the physical Android test.

The additional DevPilot verification job stalled waiting for its browser reply and was stopped. The local verification command completed independently.

## Remaining acceptance checks

Start a real Codex task in a managed PTY. Confirm the phone can answer a real Codex interaction. Lock the phone, change networks, reopen PocketPilot and reconnect to that same PTY. Check native notification delivery while Android permits the app to run. Test optional login startup separately. None of these are inferred from the automated checks.

The DevPilot agent generated the initial Windows and mobile code. It encountered a patch retry limit and a Flutter verification failure. Corrections and direct test runs are recorded separately from DevPilot's own run status.
