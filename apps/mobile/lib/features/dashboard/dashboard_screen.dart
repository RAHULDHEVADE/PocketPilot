import 'package:material_ui/material_ui.dart';

import '../../core/network/agent_controller.dart';
import '../../core/network/agent_protocol.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.controller,
    required this.onOpenSession,
    required this.onCreateSession,
    required this.onSettings,
  });
  final AgentController controller;
  final ValueChanged<AgentSession> onOpenSession;
  final VoidCallback onCreateSession;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'PocketPilot',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.4),
            ),
            Text(
              'REMOTE WORKSPACE',
              style: TextStyle(
                fontSize: 9,
                letterSpacing: 1.5,
                color: Color(0xFF84929F),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: onSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: onCreateSession,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New terminal'),
      ),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final running = controller.sessions
              .where((session) => session.isRunning)
              .length;
          return RefreshIndicator(
            onRefresh: () async => controller.requestSessionList(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
              children: [
                _LaptopCard(
                  hostname: controller.hostname ?? 'Windows laptop',
                  connected: controller.isConnected,
                  running: running,
                  onDisconnect: controller.disconnect,
                ),
                const SizedBox(height: 26),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Your sessions',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${controller.sessions.length} TOTAL',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1,
                        color: Colors.white.withValues(alpha: .45),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (controller.sessions.isEmpty)
                  const _EmptySessions()
                else
                  ...controller.sessions.map(
                    (session) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _SessionCard(
                        session: session,
                        onTap: () => onOpenSession(session),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LaptopCard extends StatelessWidget {
  const _LaptopCard({
    required this.hostname,
    required this.connected,
    required this.running,
    required this.onDisconnect,
  });
  final String hostname;
  final bool connected;
  final int running;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF18352F), Color(0xFF14241F)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0x4438D9A9)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: const Color(0x3338D9A9),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(
                Icons.laptop_windows_rounded,
                color: Color(0xFF38D9A9),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hostname,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: connected
                              ? const Color(0xFF38D9A9)
                              : Colors.orange,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        connected ? 'Connected securely' : 'Offline',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: .65),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (connected)
              IconButton(
                tooltip: 'Disconnect',
                onPressed: onDisconnect,
                icon: const Icon(Icons.power_settings_new_rounded),
              ),
          ],
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            _Metric(value: '$running', label: 'RUNNING'),
            const SizedBox(width: 28),
            _Metric(value: 'Tailscale', label: 'NETWORK'),
            const Spacer(),
            const Icon(
              Icons.shield_outlined,
              color: Color(0xFF38D9A9),
              size: 20,
            ),
          ],
        ),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label});
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
      ),
      Text(
        label,
        style: TextStyle(
          fontSize: 9,
          letterSpacing: 1,
          color: Colors.white.withValues(alpha: .55),
        ),
      ),
    ],
  );
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.session, required this.onTap});
  final AgentSession session;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = session.state == 'running';
    final lost = session.state == 'lost';
    final color = active
        ? const Color(0xFF38D9A9)
        : lost
        ? const Color(0xFFF0B86B)
        : const Color(0xFF84929F);
    return Material(
      color: const Color(0xFF151C23),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  session.shell == 'cmd' ? Icons.terminal : Icons.code_rounded,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${session.shell.toUpperCase()}  ·  ${session.cwd.isEmpty ? 'Default directory' : session.cwd}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: .45),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    session.state.toUpperCase(),
                    style: TextStyle(
                      fontSize: 9,
                      letterSpacing: .8,
                      color: color,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    TimeOfDay.fromDateTime(session.updatedAt).format(context),
                    style: const TextStyle(fontSize: 10, color: Colors.white54),
                  ),
                  if (session.pid != null)
                    Text(
                      'PID ${session.pid}',
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.white.withValues(alpha: .4),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_right_rounded, color: Color(0xFF84929F)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptySessions extends StatelessWidget {
  const _EmptySessions();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 22),
    decoration: BoxDecoration(
      color: const Color(0xFF151C23),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFF27323D)),
    ),
    child: Column(
      children: [
        const Icon(Icons.terminal_rounded, size: 34, color: Color(0xFF38D9A9)),
        const SizedBox(height: 12),
        const Text(
          'No terminal sessions yet',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Create a session to start working on your laptop remotely.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            color: Colors.white.withValues(alpha: .5),
          ),
        ),
      ],
    ),
  );
}
