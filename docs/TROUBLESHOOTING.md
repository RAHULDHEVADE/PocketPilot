# Troubleshooting

| Symptom | Check |
|---|---|
| Phone shows no laptop | Confirm the same personal tailnet in both apps. Run tailscale status and tailscale ping with the phone hostname. |
| Connection refused | Keep the PocketPilot console open. Check the local /health URL. Another service on port 7722 can prevent startup. |
| Tailscale reports 502 | The proxy is reachable. Verify the local agent and the precise target in tailscale serve status. |
| Certificate or hostname error | Use the HTTPS origin printed by Serve. Confirm Tailscale DNS, the device clock and HTTPS enablement. Do not bypass certificate validation. |
| Pairing failed | Enter a fresh, complete one-time code. The code is case-sensitive and can expire or be consumed. Wait a minute after repeated failures. |
| Dashboard empty | Sessions belong to one paired device ID. Create a session under Sessions or select that device in the laptop console first. |
| Existing terminal missing | Unmanaged shells cannot be adopted. Start your tool from a PocketPilot PowerShell or CMD session. |
| Session state lost | A shutdown, crash or reboot ended process access. Create a new shell. SQLite cannot restore a process. |
| Older lines expired | The laptop's bounded history filled up. The app restores retained output and briefly shows a notice. Earlier lines cannot be recovered. |
| Terminal looks stuck | Check the status below the session name. **Replaying** means the phone is catching up. **Live** means the replay is complete. The number advances when output arrives. Tap the down arrow to jump to live output and request a redraw. This skips pending replay and keeps the shell open. A quiet shell may have nothing new to draw. |
| Codex shows “New activity” or “Back to bottom” while Live advances | Codex has its own scroll position. Tap **PgDn** on the second key row until the prompt disappears. **PgUp** moves toward older pages. The top-bar arrow only refreshes the terminal view. It never sends a key into your running program. |
| No Android alert | Enable notifications in Settings and grant Android permission. Background restrictions can suspend the socket. Reopen the app to refresh. |
| CLI command missing | Verify the executable is on the user PATH before starting the agent. PowerShell uses -NoProfile. Use an absolute executable path if necessary. |
| Android test app disappeared | Flutter integration tests can remove the separate debug package on teardown. Install the signed arm64 APK for normal use. |
| USB installation stalls | Check adb devices, keep the device unlocked, and approve the installation on the phone. Do not disable Android security features. |
| ConPTY launch or shutdown error | Use the locked Windows x64 Node and node-pty versions. Run npm ci in services/windows-agent and npm test at the root. Avoid changing the ConPTY DLL option without repeating the resize and disconnect tests. |
| Unexpected exit after phone test | Check the exit status of the Node harness as well as Flutter's test result. A native exit code was observed once after assertions passed. Capture Windows Application event metadata and reproduce in an isolated test before treating it as fixed. |

Do not paste pairing codes, bearer tokens or private terminal transcripts into bug reports. The local console provides status and device management. Review the security guide before sharing diagnostics.
