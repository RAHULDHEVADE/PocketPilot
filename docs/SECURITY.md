# Security and recovery

A pairing grants interactive command execution as the current Windows user. A terminal can read that user's files, run programs, access local network services, or change the system. Directory validation only limits the initial working directory. It cannot confine commands after startup. Use a non-administrator account and a dedicated development account for stronger separation.

## Boundaries

- Bind IPv4 loopback only. Restrict tailnet access to this laptop on 443 to the intended devices through [Tailscale access controls](https://tailscale.com/docs/features/access-control). Keep Funnel disabled. Review all Serve mappings when using shared machines. A private reverse proxy continues to forward to its local port even if another process later binds that port.
- The Android release accepts a single HTTPS machine origin under ts.net. It rejects alternate paths, ports, user info, insecure schemes and HTTP redirects. TLS certificate validation stays enabled. Verify the hostname visually before pairing. Issuing an HTTPS certificate can record the DNS name in public transparency logs.
- The server rejects browser Origin headers, binary messages and frames over 32 KiB. Authentication is due in 10 seconds. Five simultaneous sockets, 60 upgrades per minute and 1800 requests per socket per minute are allowed. The default authentication budget is 20 attempts per minute, reset on success. The proxy may share a single source address across devices. Send terminal input in chunks no larger than 16 KiB.
- Pairing codes are generated with 24 random bytes and consumed once. Normal codes expire after five minutes. Tokens contain 32 random bytes. The server stores SHA-256 hashes in %LOCALAPPDATA%\PocketPilot\agent.sqlite. Protect this file and its journal files with Windows account controls. Session metadata and audit records are local plaintext. There is no automatic audit retention schedule.
- Terminal text stays in bounded volatile buffers. Shell history, third-party CLI logs, crash dumps and the visible local console may independently retain sensitive data. Keep secrets out of session names. Android backup is disabled, the window is protected against routine screenshots, and notification messages exclude terminal text.
- App settings can forget credentials locally. To invalidate a token, run `devices` and `revoke DEVICE_ID` on the laptop. This disconnects the active socket. Revocation doesn't undo commands or terminate every process the device may have started. End unwanted shells explicitly. Never post pairing credentials in a support message.

## Lost phone

Revoke the device in the local console. Remove it from the tailnet. Review running processes and rotate any credentials exposed through terminals. Stop the agent and remove its Serve binding if necessary. Pair again with a fresh code only when the phone is secure. Back up the release signing key separately from the source code.
