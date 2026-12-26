import 'package:material_ui/material_ui.dart';

/// Closes its page once what the page shows is gone: deleted, or left behind
/// in another space.
class ClosesWhenGone extends StatefulWidget {
  /// Creates the watcher around the page.
  const new({required this.exists, required this.child, super.key});

  /// Whether what the page shows is there; `null` while nothing tells.
  final bool? exists;

  /// The page.
  final Widget child;

  @override
  State<ClosesWhenGone> createState() => _ClosesWhenGoneState();
}

class _ClosesWhenGoneState extends State<ClosesWhenGone> {
  bool _existed = false;

  @override
  void initState() {
    super.initState();
    _existed = widget.exists ?? false;
  }

  @override
  void didUpdateWidget(ClosesWhenGone oldWidget) {
    super.didUpdateWidget(oldWidget);
    final exists = widget.exists;
    if (exists == null || exists == _existed) return;
    _existed = exists;
    if (!exists) WidgetsBinding.instance.addPostFrameCallback((_) => _close());
  }

  void _close() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
