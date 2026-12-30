import 'package:material_ui/material_ui.dart';

import '../../core/network/agent_controller.dart';
import '../../core/notifications/notification_bridge.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});
  final AgentController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _notifications = NotificationBridge();

  bool _requestingPermission = false;

  Future<void> _requestPermission() async {
    setState(() => _requestingPermission = true);
    final granted = await _notifications.requestPermission();
    if (mounted) {
      setState(() => _requestingPermission = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            granted
                ? 'Notification permission granted.'
                : 'Notification permission was not granted.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const _SectionTitle('CONNECTION'),
        SelectableText(widget.controller.origin),
        AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatic reconnect'),
            subtitle: const Text(
              'Reconnect with increasing delays when the laptop is unreachable.',
            ),
            value: widget.controller.autoReconnect,
            onChanged: widget.controller.setAutoReconnect,
          ),
        ),
        const Divider(height: 28),
        const _SectionTitle('TERMINAL'),
        Text('Font size · ${widget.controller.fontSize.toInt()}'),
        Slider(
          value: widget.controller.fontSize,
          min: 10,
          max: 22,
          divisions: 12,
          onChanged: (v) => setState(() => widget.controller.fontSize = v),
          onChangeEnd: (_) => widget.controller.savePreferences(),
        ),
        SwitchListTile(
          title: const Text('High contrast terminal'),
          value: widget.controller.highContrast,
          onChanged: (v) {
            setState(() => widget.controller.highContrast = v);
            widget.controller.savePreferences();
          },
        ),
        const Divider(height: 28),
        const _SectionTitle('NOTIFICATIONS'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Session finished'),
          subtitle: const Text('Show a generic alert when a session ends.'),
          value: widget.controller.notifyExit,
          onChanged: (value) async {
            if (value && !(await _notifications.requestPermission())) return;
            if (!mounted) return;
            setState(() => widget.controller.notifyExit = value);
            await widget.controller.savePreferences();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Connection changes'),
          subtitle: const Text(
            'Show a generic alert when connection state changes.',
          ),
          value: widget.controller.notifyConnection,
          onChanged: (value) async {
            if (value && !(await _notifications.requestPermission())) return;
            if (!mounted) return;
            setState(() => widget.controller.notifyConnection = value);
            await widget.controller.savePreferences();
          },
        ),
        OutlinedButton.icon(
          onPressed: _requestingPermission ? null : _requestPermission,
          icon: const Icon(Icons.notifications_active_outlined),
          label: Text(
            _requestingPermission
                ? 'Requesting permission...'
                : 'Request notification permission',
          ),
        ),
        const Divider(height: 28),
        const _SectionTitle('DEVICE SECURITY'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(
            Icons.delete_sweep_outlined,
            color: Color(0xFFFF8D93),
          ),
          title: const Text(
            'Forget this device',
            style: TextStyle(color: Color(0xFFFF8D93)),
          ),
          subtitle: const Text(
            'Disconnect and erase the saved agent token from secure storage.',
          ),
          onTap: () async {
            final confirm = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('Forget paired device?'),
                content: const Text(
                  'You will need a new pairing code to connect again.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Forget device'),
                  ),
                ],
              ),
            );
            if (confirm == true && mounted) {
              await widget.controller.forgetDevice();
              if (context.mounted) {
                Navigator.of(context).popUntil((route) => route.isFirst);
              }
            }
          },
        ),
        const SizedBox(height: 24),
        Text(
          'PocketPilot · Private Tailscale connection',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            color: Colors.white.withValues(alpha: .4),
          ),
        ),
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 10,
        letterSpacing: 1.3,
        fontWeight: FontWeight.w800,
        color: Color(0xFF38D9A9),
      ),
    ),
  );
}
