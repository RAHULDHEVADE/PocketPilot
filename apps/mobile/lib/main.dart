import 'package:material_ui/material_ui.dart';

import 'core/network/agent_controller.dart';
import 'core/network/agent_protocol.dart';
import 'features/connection/connection_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/sessions/session_manager_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/terminal/terminal_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PocketPilotApp());
}

class PocketPilotApp extends StatefulWidget {
  const PocketPilotApp({super.key});

  @override
  State<PocketPilotApp> createState() => _PocketPilotAppState();
}

class _PocketPilotAppState extends State<PocketPilotApp>
    with WidgetsBindingObserver {
  late final AgentController _controller;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AgentController();
    _initialize();
  }

  Future<void> _initialize() async {
    await _controller.initialize();
    if (mounted) setState(() => _initialized = true);
    if (mounted) _controller.resume();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _initialized) {
      _controller.resume();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PocketPilot',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0B0F14),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFF38D9A9),
        secondary: Color(0xFF38D9A9),
        surface: Color(0xFF151C23),
        error: Color(0xFFE16C75),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0B0F14),
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF151C23),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF27323D)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF151C23),
        hintStyle: const TextStyle(color: Color(0xFF687581)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF27323D)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF27323D)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF38D9A9)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(90, 48),
          backgroundColor: const Color(0xFF38D9A9),
          foregroundColor: const Color(0xFF07120F),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(90, 48),
          foregroundColor: const Color(0xFF38D9A9),
          side: const BorderSide(color: Color(0xFF315D50)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: Color(0xFF38D9A9),
        foregroundColor: Color(0xFF07120F),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? const Color(0xFF38D9A9)
              : null,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Color(0xFF202A34),
        behavior: SnackBarBehavior.floating,
      ),
    ),
    home: !_initialized
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => _controller.isConnected
                ? _HomeShell(controller: _controller)
                : ConnectionScreen(controller: _controller),
          ),
  );
}

class _HomeShell extends StatefulWidget {
  const _HomeShell({required this.controller});
  final AgentController controller;

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardScreen(
        controller: widget.controller,
        onOpenSession: _openSession,
        onCreateSession: () => setState(() => _index = 1),
        onSettings: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SettingsScreen(controller: widget.controller),
          ),
        ),
      ),
      SessionManagerScreen(
        controller: widget.controller,
        onOpenSession: _openSession,
      ),
    ];
    return Scaffold(
      body: Column(
        children: [
          if (widget.controller.error != null)
            SafeArea(
              bottom: false,
              child: ListTile(
                title: Text(
                  widget.controller.error!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
                trailing: IconButton(
                  onPressed: widget.controller.clearError,
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          Expanded(
            child: IndexedStack(index: _index, children: pages),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (index) => setState(() => _index = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard_rounded),
            label: 'Overview',
          ),
          NavigationDestination(
            icon: Icon(Icons.terminal_outlined),
            selectedIcon: Icon(Icons.terminal_rounded),
            label: 'Sessions',
          ),
        ],
      ),
    );
  }

  void _openSession(AgentSession session) {
    if (!session.isRunning) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This session is not running on the laptop.'),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            TerminalScreen(controller: widget.controller, session: session),
      ),
    );
  }
}
