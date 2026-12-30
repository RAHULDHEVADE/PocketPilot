import 'package:material_ui/material_ui.dart';

import '../../core/network/agent_controller.dart';
import '../../core/network/agent_protocol.dart';

class SessionManagerScreen extends StatelessWidget {
  const SessionManagerScreen({
    super.key,
    required this.controller,
    required this.onOpenSession,
  });
  final AgentController controller;
  final ValueChanged<AgentSession> onOpenSession;

  Future<void> _create(BuildContext context) async {
    final name = TextEditingController(text: 'Terminal');
    final cwd = TextEditingController();
    String shell = 'powershell';
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('New terminal session'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Session name'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: shell,
                decoration: const InputDecoration(labelText: 'Shell'),
                items: const [
                  DropdownMenuItem(
                    value: 'powershell',
                    child: Text('PowerShell'),
                  ),
                  DropdownMenuItem(value: 'cmd', child: Text('Command Prompt')),
                ],
                onChanged: (value) =>
                    setDialogState(() => shell = value ?? 'powershell'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: cwd,
                decoration: const InputDecoration(
                  labelText: 'Working directory (optional)',
                  hintText: 'Relative to agent workspace',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (result == true && name.text.trim().isNotEmpty) {
      controller.createSession(name: name.text, shell: shell, cwd: cwd.text);
    }
  }

  Future<void> _rename(BuildContext context, AgentSession session) async {
    final name = TextEditingController(text: session.name);
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Rename session'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Session name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == true && name.text.trim().isNotEmpty) {
      controller.renameSession(session.id, name.text);
    }
  }

  Future<void> _close(BuildContext context, AgentSession session) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Close session?'),
        content: Text('Close ${session.name} and stop its shell process?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep open'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Close session'),
          ),
        ],
      ),
    );
    if (confirm == true) controller.closeSession(session.id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Session manager')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _create(context),
      icon: const Icon(Icons.add),
      label: const Text('Create'),
    ),
    body: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '${controller.sessions.length} sessions',
            style: TextStyle(
              color: Colors.white.withValues(alpha: .55),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          ...controller.sessions.map(
            (session) => Card(
              child: ListTile(
                onTap: () => onOpenSession(session),
                leading: Icon(
                  session.isRunning
                      ? Icons.terminal_rounded
                      : Icons.history_rounded,
                  color: session.isRunning
                      ? const Color(0xFF38D9A9)
                      : Colors.white54,
                ),
                title: Text(session.name),
                subtitle: Text('${session.shell} · ${session.state}'),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'rename') _rename(context, session);
                    if (value == 'close') _close(context, session);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('Rename')),
                    PopupMenuItem(value: 'close', child: Text('Close')),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
