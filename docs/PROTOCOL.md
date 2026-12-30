# PocketPilot wire protocol

See the [v1 message reference](../packages/protocol/PROTOCOL.md) for envelopes, event names, payloads, defaults and local commands. The authoritative client validator is [messages.ts](../services/windows-agent/src/protocol/messages.ts).

## Reconnection

A single socket may attach to one owned session at a time. When attached, consume the session.attached response before its terminal.output frames. Each chunk has a monotonically increasing integer seq within its PTY. Do not set the receive cursor to latestSeq before applying replay. It describes the end of the pending replay.

Send afterSeq equal to the last received sequence when resuming a live terminal screen. Send zero when recreating a view. If truncated is true, reset the display and inform the user that earlier output was evicted. An incomplete ANSI history can leave an imperfect screen. Refresh the TUI when needed. Never replay old keyboard input.

An explicit jump to live output skips remaining history through the last advertised replay boundary. The client sends another attach for the same session with the greater of that boundary and its last received sequence. It accepts only the current attach request ID. Later output, including chunks generated during the round trip, is still delivered. On a truncated attach or manual jump, the client requests a one-column resize and restores the viewport to encourage interactive tools to repaint.

The session object includes id, name, shell, cwd, pid, state, cols, rows, createdAt, updatedAt and exitCode. Timestamps use milliseconds since the Unix epoch. Running, exited and lost states are encoded in lowercase. The API returns the starting working directory. Changing directory in the shell does not update this field.

The 0.1.3 client keeps the last detached emulator in memory while paired and connected. Reopening that screen can resume at its last rendered sequence. A new emulator always starts at zero. See [the attachment options](../packages/protocol/PROTOCOL.md) for optional replay batching.
