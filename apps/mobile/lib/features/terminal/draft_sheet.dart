import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../core/network/agent_controller.dart';

Future<void> showDraft(
  BuildContext context,
  AgentController controller,
  String id,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _DraftSheet(controller, id),
  );
}

class _DraftSheet extends StatefulWidget {
  const _DraftSheet(this.controller, this.id);
  final AgentController controller;
  final String id;

  @override
  State<_DraftSheet> createState() => _DraftSheetState();
}

class _DraftSheetState extends State<_DraftSheet> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final value = _text.text;
    final c = widget.controller;
    if (value.isEmpty ||
        RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]').hasMatch(value)) {
      setState(() => _error = 'Use one line without control characters.');
      return;
    }
    if (utf8.encode(value).length > 16384) {
      setState(() => _error = 'Text is larger than 16 KiB.');
      return;
    }
    if (!c.attached ||
        c.replaying ||
        c.activeSessionId != widget.id ||
        !c.sendTerminalInput(value)) {
      setState(
        () => _error = 'Wait for this terminal to be live, then try again.',
      );
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        MediaQuery.viewInsetsOf(context).bottom + 12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Draft on phone',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sends one line without Enter. Use only at a text prompt. Avoid passwords.',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _text,
            autofocus: true,
            minLines: 1,
            maxLines: 4,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            textCapitalization: TextCapitalization.none,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: 'Type a command or reply',
              errorText: _error,
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Discard'),
              ),
              const SizedBox(width: 10),
              FilledButton(onPressed: _send, child: const Text('Send text')),
            ],
          ),
        ],
      ),
    ),
  );
}
