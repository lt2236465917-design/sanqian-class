import 'package:flutter/material.dart';

/// Keep native back navigation for untouched pages. An active write must
/// finish before the page can close. Explicit saves return via Navigator.pop.
class ScheduleDraftGuard extends StatefulWidget {
  final bool changed;
  final bool saving;
  final String discardMessage;
  final Widget child;

  const ScheduleDraftGuard({
    super.key,
    required this.changed,
    required this.saving,
    this.discardMessage = '离开后，本次填写的内容不会保留。',
    required this.child,
  });

  @override
  State<ScheduleDraftGuard> createState() => _ScheduleDraftGuardState();
}

class _ScheduleDraftGuardState extends State<ScheduleDraftGuard> {
  bool _asking = false;

  Future<void> _back(bool popped, Object? result) async {
    if (popped || widget.saving || _asking || !widget.changed) return;
    _asking = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('放弃未保存的修改？'),
        content: Text(widget.discardMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('放弃修改'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('继续编辑'),
          ),
        ],
      ),
    );
    _asking = false;
    if (mounted && discard == true && !widget.saving) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !widget.changed && !widget.saving,
    onPopInvokedWithResult: _back,
    child: widget.child,
  );
}
