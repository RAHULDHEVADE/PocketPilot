# Architecture

The private connection goes from the Android app through Tailscale Serve over WSS on 443 to an HTTP upgrade on 127.0.0.1:7722/ws. Only a paired device can send shell actions. The Windows process owns the PTYs independently of the socket.

## Windows

- Node.js 24 and TypeScript in strict mode. Node's built-in SQLite stores hashed credentials, pairing expiry, ownership, shell, starting directory, dimensions, state, PID, timestamps and audit metadata. Node 24.14.1 emits an experimental SQLite warning.
- The ws server validates client envelopes with Zod. The local console and the WebSocket dispatcher use the same session manager. WebSocket messages are authorized against the paired device ID. There is no remote file browsing endpoint.
- The terminal layer uses node-pty 1.2.0-beta.19 with the Windows system ConPTY. The earlier stable package had cleanup problems in testing. The alternate bundled ConPTY stalled after a resize. The agent waits for a real PID before returning a session. Standard output and standard error are merged in the PTY.
- Up to eight terminal slots hold independent processes. Each has a memory-only replay queue capped at 1 MiB and 4096 output chunks. Exited queues can be reclaimed. Lists return at most 100 rows with live sessions first. A detached session continues to execute. Only metadata survives a restart. The agent marks previously running records lost after it acquires the listener.
- Stale sockets are closed after missed pongs. Slow readers are disconnected when WebSocket output queues exceed 4 MiB. They can reattach for retained history.

## Android

Flutter uses the xterm_plus ANSI terminal, a real two-way WebSocket, per-device Android secure storage, and a native Kotlin notification channel. The phone stores the exact origin with the token. Reconnection uses increasing delays up to 30 seconds. An active terminal reattaches immediately after authentication. The client retains one detached emulator in memory for the same session and resumes at its last rendered sequence. Manual disconnect and credential changes clear the cached screen. Cold opens fetch retained output. Old input is never resent automatically.

The client writes the first live chunk immediately, groups bursts until a frame or a 16,384-character threshold, and keeps terminal responses disabled during replay. Keyboard-driven viewport changes settle for 65 ms before resizing the PTY. The latency indicator measures application ping to pong with a monotonic timer every five seconds. A local draft goes to the socket in one explicit action without an Enter key.

The client can alert on connection changes, errors and attached terminal exits when allowed to run. There is no cloud push provider, Android foreground service or guaranteed background delivery. A process paused or killed by Android may see events only on reconnect. PocketPilot cannot recognize every arbitrary CLI question or task completion. The notification text excludes terminal contents.

## Compatibility and cost

Test host used Windows 11 x64, Node 24.14.1, npm 11.11.0, Flutter 3.50.3, Dart 3.14.3 and Android 16 on a OnePlus Nord CE5. Lockfiles describe exact transitive versions. Direct JavaScript dependencies node-pty, ws and Zod use the MIT license. xterm_plus 4.2.0 (MIT) provides the emulator and flutter_secure_storage 11.2.0 (BSD-3-Clause) the encrypted device store. Check the package licenses and notices in the resolved dependencies before redistributing.

Core execution and storage are local. Tailscale supplies coordination and private transport for remote use. Its [Personal plan](https://tailscale.com/pricing?plan=personal) lists six users and unlimited user devices for qualifying personal use. The product has no dependency on a paid model, remote database, hosting subscription or notification provider.
