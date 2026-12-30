# PocketPilot protocol v1

PocketPilot provides private access to the owner's Windows terminal through a Flutter client connected over the owner's Tailscale network. The agent binds only to `127.0.0.1:7722` by default. Tailscale Serve provides HTTPS access to `/ws`. The agent itself does not expose a public listener. WebSocket messages are UTF-8 JSON text frames. Binary frames are rejected.

## Envelope

Every client and server message uses this envelope:

```json
{
  "version": 1,
  "type": "message.name",
  "requestId": "client-generated-id",
  "sessionId": "optional-session-id",
  "payload": {}
}
```

`version` must equal `1`. `requestId` is a non-empty string of at most 128 characters. `sessionId` is present for session-scoped messages. `payload` is always an object. Unknown fields are rejected in client messages. The server responds with the same `requestId` for request/response operations.

## Client messages

### `auth.authenticate`

Pair a new device or authenticate an existing paired device. Exactly one authentication method is supplied.

Pairing payload:

```json
{"pairingCode":"single-use-code","deviceName":"My phone"}
```

Token payload:

```json
{"token":"previously-issued-device-token"}
```

Pairing codes expire after five minutes and are single-use. A successful pairing returns the device token once. The agent stores only its SHA-256 hash. The client must protect the returned token locally.

### `session.create`

```json
{"name":"Development","shell":"powershell","cwd":"projects/demo"}
```

`shell` is `powershell` or `cmd`. `cwd` is an optional path relative to the configured agent root. Absolute paths and paths resolving outside that root are rejected. The default shell is PowerShell when the caller omits a shell only in the local console workflow. The WebSocket request requires an explicit shell.

### `session.list`

```json
{}
```

Lists only sessions owned by the authenticated device.

### `session.rename`

```json
{"name":"New session name"}
```

Requires `sessionId`. Names are trimmed and limited to 64 characters.

### `session.attach`

```json
{"afterSeq":120}
```

Requires `sessionId`. `afterSeq` is optional and non-negative. The server sends retained terminal output newer than this sequence, together with explicit replay truncation metadata when earlier output is no longer available.

If and only if `auth.success` advertises `compactReplay: true`, the client can send `compactReplay: true` in the attach payload. The server then joins adjacent history chunks up to 16 KiB per frame, keeping larger individual chunks intact. The frame's `seq` identifies its final chunk. Apply the whole frame before saving the cursor. Live output is forwarded immediately. Clients omitting this option receive individual chunks.

### `session.detach`

```json
{}
```

Requires `sessionId`. Detaching stops forwarding output to that connection but does not terminate the PTY.

### `session.close`

```json
{}
```

Requires `sessionId`. Closes the PTY session after checking ownership.

### `terminal.input`

```json
{"data":"command or interactive terminal input"}
```

Requires `sessionId`. Input is limited to 16,384 UTF-8 bytes per message. The complete JSON frame must also fit within 32 KiB.

### `terminal.resize`

```json
{"cols":120,"rows":35}
```

Requires `sessionId`. Columns must be 20–300 and rows 5–120.

### `terminal.signal`

```json
{"signal":"SIGINT"}
```

Requires `sessionId`. Use `SIGINT` for Ctrl+C and `SIGTERM` for termination. `SIGBREAK` returns `UNSUPPORTED_SIGNAL` on Windows.

### `agent.ping`

```json
{}
```

Requests an application-level pong response.

## Server messages

| Type | Payload |
|---|---|
| `auth.success` | `{deviceId, hostname, token?, compactReplay?}`. `token` is returned only after successful pairing. |
| `auth.failure` | `{code, message}` |
| `session.created` | `{session}` |
| `session.list.result` | `{sessions}` |
| `session.attached` | `{session, oldestSeq, latestSeq, truncated}` |
| `session.detached` | `{sessionId}` |
| `session.renamed` | `{sessionId, name}` |
| `session.closed` | `{sessionId}` |
| `terminal.output` | `{data, seq}` |
| `terminal.exit` | `{exitCode, signal?}` |
| `terminal.error` | `{code, message}` |
| `agent.status` | `{hostname, version}` |
| `agent.pong` | `{timestamp}` |

## Security and lifecycle

- Pairing is initiated explicitly from the local console. Startup never creates or prints a pairing code automatically.
- The agent listens on loopback only. Tailscale Serve is the HTTPS ingress. no public port forwarding is required.
- Browser-originated WebSocket handshakes are rejected. The native client does not send a browser Origin header.
- The agent enforces connection limits, message-size limits, authentication deadlines, per-connection and authentication rate limits, and WebSocket ping/pong heartbeats.
- Authentication tokens and pairing codes are never written to logs or audit records. SQLite stores token hashes only under `%LOCALAPPDATA%\PocketPilot`.
- Session ownership is checked for every session operation. A device cannot list, attach to, rename, input to, resize, signal, or close another device's session.
- Terminal output is not audited. Audit records contain event metadata only.
- PTYs survive mobile disconnection. On agent restart, previously running sessions are marked `lost`. their old processes are not assumed to be recoverable.
- The default shell is `powershell.exe -NoLogo -NoProfile`. The alternative is `cmd.exe /D`. Executables are fixed by the agent. clients cannot supply arbitrary executable paths or environment variables.
- Working directories are restricted to the configured root, including realpath and symlink checks. Only explicitly allowlisted environment settings may be passed to child processes.

## Local console commands

The local agent console provides these commands:

| Command | Purpose |
|---|---|
| `pair` | Generate and print one short-lived, single-use pairing code. |
| `devices` | List paired devices and their revocation state. |
| `revoke <device-id>` | Revoke a device, invalidate its token and immediately disconnect its active connections. |
| `status` | Display listener, connection and session status without secrets. |
| `use <device-id>` | Select an active paired device as the owner for subsequently created local sessions. |
| `open powershell [name] [cwd]` | Create a PowerShell session owned by the selected device. |
| `open cmd [name] [cwd]` | Create a Command Prompt session owned by the selected device. |
| `attach <session-id>` | Forward terminal output and local keyboard input to the PTY. |
| `Ctrl+]` | Stop local forwarding without killing the PTY. |
| `stop` | Safely stop the agent and its managed PTYs. |

Use `devices` to discover paired device IDs, then run `use <device-id>` before `open`. The `open` command creates a session owned by that selected paired device. The selection is local-console context only. It does not grant another remote device access. `attach <session-id>` forwards local keyboard input and PTY output. Ctrl+] detaches without terminating the PTY. Ctrl+C is forwarded to the shell.

## Transport constraints

The WebSocket endpoint is `/ws`. The default local bind is `127.0.0.1:7722`. The port is configurable. The client connects through the owner's Tailscale Serve HTTPS URL, not through a public IP or an exposed LAN listener. TLS termination is provided by Tailscale Serve.
