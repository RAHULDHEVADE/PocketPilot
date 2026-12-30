import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm_plus/xterm_plus.dart';

import '../../core/network/agent_controller.dart';
import '../../core/network/agent_protocol.dart';
import 'draft_sheet.dart';

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({
    super.key,
    required this.controller,
    required this.session,
  });
  final AgentController controller;
  final AgentSession session;

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  late final Terminal _terminal;
  late final TerminalController _terminalController;
  final _scroll = ScrollController();
  final _shownSequence = ValueNotifier<int>(0);
  Timer? _statusTimer;
  bool _replaying = false;
  final _pending = StringBuffer();
  bool _pendingReplay = false;
  int? _frame;
  int _rendered = 0;
  int _pendingSeq = 0;
  Timer? _resizeTimer;
  StreamSubscription<TerminalChunk>? _chunksSubscription;
  late double _fontSize;
  bool _attached = false;
  bool _showKeyboard = true;

  void _followLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (position.hasContentDimensions) {
        _scroll.jumpTo(position.maxScrollExtent);
      }
    });
  }

  void _jumpToLive() {
    _flush();
    _followLatest();
    widget.controller.jumpToLive();
  }

  void _flush() {
    if (_pending.isEmpty) return;
    final data = _pending.toString();
    _pending.clear();
    _replaying = _pendingReplay;
    try {
      _terminal.write(data);
      _rendered = _pendingSeq;
    } finally {
      _replaying = false;
    }
  }

  void _receive(TerminalChunk chunk) {
    if (widget.controller.activeSessionId != widget.session.id) return;
    // Keep terminal replies disabled for every historical byte, even when
    // replay and the first live output arrive during the same display frame.
    if (_pendingReplay != chunk.replayed) _flush();
    _pendingReplay = chunk.replayed;
    _pendingSeq = chunk.sequence;
    _pending.write(chunk.data);
    final first = _frame == null;
    if (first) {
      _frame = SchedulerBinding.instance.scheduleFrameCallback((_) {
        _frame = null;
        _flush();
      });
    }
    if ((first && !chunk.replayed) ||
        _pending.length >= 16384 ||
        chunk.lastReplay ||
        chunk.sequence == 0) {
      _flush();
    }
    if (chunk.lastReplay) _followLatest();
    if (_statusTimer?.isActive != true) {
      _statusTimer = Timer(const Duration(milliseconds: 180), () {
        _shownSequence.value = _rendered;
      });
    }
  }

  void _detach() {
    if (!_attached) return;
    _flush();
    final c = widget.controller;
    if (c.activeSessionId == widget.session.id) {
      if (widget.session.isRunning) {
        c.cacheScreen(widget.session.id, _terminal, _rendered);
      }
      c.detachSession();
    }
    _attached = false;
  }

  static const _functionKeys = [
    '\x1bOP',
    '\x1bOQ',
    '\x1bOR',
    '\x1bOS',
    '\x1b[15~',
    '\x1b[17~',
    '\x1b[18~',
    '\x1b[19~',
    '\x1b[20~',
    '\x1b[21~',
    '\x1b[23~',
    '\x1b[24~',
  ];

  @override
  void initState() {
    super.initState();
    final saved = widget.controller.takeScreen(widget.session.id);
    _terminal = saved?.terminal ?? Terminal(maxLines: 5000);
    _rendered = saved?.sequence ?? 0;
    _shownSequence.value = _rendered;
    _terminalController = TerminalController();
    _fontSize = widget.controller.fontSize;
    _terminal.onOutput = (data) {
      if (!_replaying) widget.controller.sendTerminalInput(data);
    };
    _chunksSubscription = widget.controller.terminalChunks.listen(_receive);
    _terminal.onResize = (width, height, pixelWidth, pixelHeight) {
      _resizeTimer?.cancel();
      // Keyboard animations generate multiple intermediate widths and heights.
      _resizeTimer = Timer(const Duration(milliseconds: 65), () {
        if (_attached &&
            widget.controller.activeSessionId == widget.session.id) {
          widget.controller.resizeTerminal(width, height);
        }
      });
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.controller.isConnected) return;
      _attached = true;
      _resizeTimer?.cancel();
      widget.controller.resizeTerminal(
        _terminal.viewWidth,
        _terminal.viewHeight,
      );
      widget.controller.attachSession(widget.session.id, afterSeq: _rendered);
      if (_rendered > 0) _followLatest();
    });
  }

  @override
  void dispose() {
    _detach();
    if (_frame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_frame!);
    }
    _terminal.onOutput = null;
    _terminal.onResize = null;
    _resizeTimer?.cancel();
    _chunksSubscription?.cancel();
    _statusTimer?.cancel();
    _shownSequence.dispose();
    _scroll.dispose();
    _terminalController.dispose();
    super.dispose();
  }

  Widget _key(String label, String value, {double width = 42}) => SizedBox(
    width: width,
    height: 38,
    child: Material(
      color: const Color(0xFF202A34),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => widget.controller.sendTerminalInput(value),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFE1E8EE),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.session.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          AnimatedBuilder(
            animation: Listenable.merge([
              widget.controller,
              _shownSequence,
              widget.controller.latencyMs,
            ]),
            builder: (context, _) {
              final c = widget.controller;
              final status = !c.isConnected
                  ? 'Offline'
                  : !c.attached
                  ? 'Detached'
                  : c.replaying
                  ? 'Replaying'
                  : widget.session.isRunning
                  ? 'Live'
                  : 'Exited';
              final ping = c.isConnected ? c.latencyMs.value : null;
              return Text(
                '$status #${_shownSequence.value}${ping == null ? '' : ' · $ping ms'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: status == 'Live'
                      ? const Color(0xFF38D9A9)
                      : const Color(0xFF94A3B8),
                ),
              );
            },
          ),
        ],
      ),
      actions: [
        AnimatedBuilder(
          animation: widget.controller,
          builder: (context, _) => IconButton(
            tooltip: 'Jump to live output',
            onPressed: widget.controller.attached && widget.session.isRunning
                ? _jumpToLive
                : null,
            icon: const Icon(Icons.vertical_align_bottom_rounded),
          ),
        ),
        IconButton(
          tooltip: 'Decrease font size',
          onPressed: () => setState(
            () => _fontSize = (_fontSize - 1).clamp(10, 22).toDouble(),
          ),
          icon: const Icon(Icons.text_decrease_rounded),
        ),
        IconButton(
          tooltip: 'Increase font size',
          onPressed: () => setState(
            () => _fontSize = (_fontSize + 1).clamp(10, 22).toDouble(),
          ),
          icon: const Icon(Icons.text_increase_rounded),
        ),
        PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'detach') {
              _detach();
              Navigator.pop(context);
            }
            if (value == 'reattach') {
              _flush();
              _rendered = 0;
              _terminal.write('\x1bc');
              _attached = true;
              widget.controller.attachSession(widget.session.id);
            }
            if (value == 'keyboard') {
              setState(() => _showKeyboard = !_showKeyboard);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'detach', child: Text('Detach terminal')),
            PopupMenuItem(value: 'reattach', child: Text('Reattach terminal')),
            PopupMenuItem(value: 'keyboard', child: Text('Toggle extra keys')),
          ],
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          AnimatedBuilder(
            animation: widget.controller,
            builder: (context, _) {
              final c = widget.controller;
              if (c.attached && c.error == null) return const SizedBox.shrink();
              return ListTile(
                dense: true,
                title: Text(
                  c.error ??
                      (c.isConnected
                          ? 'Waiting for terminal or session exited'
                          : 'Laptop disconnected'),
                  style: const TextStyle(color: Colors.amber),
                ),
                trailing: c.isConnected
                    ? IconButton(
                        onPressed: c.clearError,
                        icon: const Icon(Icons.close),
                      )
                    : TextButton(
                        onPressed: c.resume,
                        child: const Text('Reconnect'),
                      ),
              );
            },
          ),
          AnimatedBuilder(
            animation: widget.controller,
            builder: (context, _) => widget.controller.replayTruncated
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    color: const Color(0xFF49391F),
                    child: Text(
                      widget.controller.replaying
                          ? 'Older lines expired. Restoring recent output…'
                          : 'Older lines expired. Recent output restored.',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFFFD28B),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: Container(
              color: const Color(0xFF080C10),
              padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
              child: TerminalView(
                _terminal,
                controller: _terminalController,
                scrollController: _scroll,
                autofocus: true,
                enableSuggestions: false,
                theme: widget.controller.highContrast
                    ? TerminalThemes.whiteOnBlack
                    : TerminalThemes.defaultTheme,
                backgroundOpacity: 1,
                textStyle: TerminalStyle(
                  fontSize: _fontSize,
                  fontFamily: 'monospace',
                  height: 1.15,
                ),
              ),
            ),
          ),
          if (_showKeyboard)
            Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
              decoration: const BoxDecoration(
                color: Color(0xFF111820),
                border: Border(top: BorderSide(color: Color(0xFF27323D))),
              ),
              child: Column(
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _key('ESC', '\x1b'),
                        const SizedBox(width: 5),
                        _key('TAB', '\t'),
                        const SizedBox(width: 5),
                        _key('↵', '\r'),
                        const SizedBox(width: 5),
                        _key('⌫', '\x7f'),
                        const SizedBox(width: 5),
                        _key('↑', '\x1b[A'),
                        const SizedBox(width: 5),
                        _key('↓', '\x1b[B'),
                        const SizedBox(width: 5),
                        _key('←', '\x1b[D'),
                        const SizedBox(width: 5),
                        _key('→', '\x1b[C'),
                        const SizedBox(width: 5),
                        _key('CTRL+C', '\x03', width: 58),
                        const SizedBox(width: 5),
                        _key('CTRL+D', '\x04', width: 58),
                        const SizedBox(width: 5),
                        _key('CTRL+Z', '\x1a', width: 58),
                      ],
                    ),
                  ),
                  const SizedBox(height: 7),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        SizedBox(
                          height: 38,
                          child: TextButton.icon(
                            onPressed: () => showDraft(
                              context,
                              widget.controller,
                              widget.session.id,
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: const Text('Draft'),
                          ),
                        ),
                        const SizedBox(width: 5),
                        _key('PgUp', '\x1b[5~', width: 50),
                        const SizedBox(width: 5),
                        _key('PgDn', '\x1b[6~', width: 50),
                        const SizedBox(width: 5),
                        for (
                          var index = 0;
                          index < _functionKeys.length;
                          index++
                        ) ...[
                          _key(
                            'F${index + 1}',
                            _functionKeys[index],
                            width: 38,
                          ),
                          if (index != _functionKeys.length - 1)
                            const SizedBox(width: 5),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
