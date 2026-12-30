import 'package:material_ui/material_ui.dart';

import '../../core/network/agent_controller.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key, required this.controller});
  final AgentController controller;

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  late final _origin = TextEditingController(text: widget.controller.origin);
  final _code = TextEditingController();
  final _deviceName = TextEditingController(text: 'PocketPilot Mobile');
  bool _busy = false;
  bool _showPairing = false;

  @override
  void dispose() {
    _origin.dispose();
    _code.dispose();
    _deviceName.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.controller.error ?? error.toString()),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 44, 24, 32),
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0x2638D9A9),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(
                    Icons.terminal_rounded,
                    color: Color(0xFF38D9A9),
                    size: 34,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'PocketPilot',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your laptop. In your pocket.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .58),
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 36),
                AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) => _ConnectionStatus(
                    connected: controller.isConnected,
                    busy:
                        _busy ||
                        controller.isConnecting ||
                        controller.isReconnecting,
                    hostname: controller.hostname,
                  ),
                ),
                const SizedBox(height: 24),
                if (controller.error != null) ...[
                  _ErrorPanel(message: controller.error!),
                  const SizedBox(height: 18),
                ],
                if (_showPairing || !controller.hasSavedCredentials)
                  _Field(
                    label: 'TAILSCALE ADDRESS',
                    controller: _origin,
                    hint: 'https://machine.tailnet.ts.net',
                  )
                else
                  Text(controller.origin),
                const SizedBox(height: 16),
                if (_showPairing || !controller.hasSavedCredentials) ...[
                  _Field(
                    label: 'ONE-TIME PAIRING CODE',
                    controller: _code,
                    hint: 'Paste the code from your laptop',
                    obscure: true,
                  ),
                  const SizedBox(height: 16),
                  _Field(
                    label: 'DEVICE NAME',
                    controller: _deviceName,
                    hint: 'PocketPilot Mobile',
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: (_busy || controller.isConnecting)
                        ? null
                        : () => _run(
                            () => controller.pair(
                              origin: _origin.text,
                              pairingCode: _code.text,
                              deviceName: _deviceName.text,
                            ),
                          ),
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Pair and connect'),
                  ),
                  if (controller.hasSavedCredentials)
                    TextButton(
                      onPressed: () => setState(() => _showPairing = false),
                      child: const Text('Back to saved device'),
                    ),
                ] else ...[
                  FilledButton.icon(
                    onPressed: (_busy || controller.isConnecting)
                        ? null
                        : () => _run(controller.connectSaved),
                    icon: const Icon(Icons.power_rounded),
                    label: const Text('Connect to laptop'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: (_busy || controller.isConnecting)
                        ? null
                        : () => setState(() => _showPairing = true),
                    icon: const Icon(Icons.add_link_rounded),
                    label: const Text('Pair another device'),
                  ),
                ],
                const SizedBox(height: 28),
                Text(
                  'Private connection over your Tailscale network. Credentials stay in Android secure storage.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .4),
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionStatus extends StatelessWidget {
  const _ConnectionStatus({
    required this.connected,
    required this.busy,
    this.hostname,
  });
  final bool connected;
  final bool busy;
  final String? hostname;
  @override
  Widget build(BuildContext context) {
    final color = connected ? const Color(0xFF38D9A9) : const Color(0xFFF0B86B);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF151C23),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF27323D)),
      ),
      child: Row(
        children: [
          if (busy)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(
              connected ? Icons.check_circle_rounded : Icons.cloud_off_rounded,
              color: color,
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  connected
                      ? 'Laptop connected'
                      : busy
                      ? 'Connecting securely'
                      : 'Not connected',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (hostname != null)
                  Text(
                    hostname!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: .5),
                    ),
                  ),
              ],
            ),
          ),
          if (connected)
            const Icon(
              Icons.shield_rounded,
              color: Color(0xFF38D9A9),
              size: 20,
            ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    required this.hint,
    this.obscure = false,
  });
  final String label;
  final TextEditingController controller;
  final String hint;
  final bool obscure;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: 10,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
          color: Colors.white.withValues(alpha: .5),
        ),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        obscureText: obscure,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(hintText: hint),
      ),
    ],
  );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0x33E16C75),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      message,
      style: const TextStyle(color: Color(0xFFFF9A9F), fontSize: 12),
    ),
  );
}
