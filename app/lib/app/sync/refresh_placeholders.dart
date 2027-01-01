import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/loading_placeholders.dart';
import 'package:zeni/features/accounts/presentation/bank_syncs_running.dart';

/// A [RefreshIndicator] whose content shows placeholders while it fetches,
/// or while the banks are asked from any page: the figures are about to
/// change. The indicator itself stays above them.
class RefreshPlaceholders extends ConsumerStatefulWidget {
  /// Creates the indicator.
  const new({required this.onRefresh, required this.child, super.key});

  /// Fetches what the page shows.
  final RefreshCallback onRefresh;

  /// The content of the page, which scrolls.
  final Widget child;

  @override
  ConsumerState<RefreshPlaceholders> createState() =>
      _RefreshPlaceholdersState();
}

class _RefreshPlaceholdersState extends ConsumerState<RefreshPlaceholders> {
  /// How many of its own fetches are going on.
  int _fetching = 0;

  Future<void> _refresh() async {
    setState(() => _fetching++);
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) setState(() => _fetching--);
    }
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: LoadingPlaceholders(
      active: _fetching > 0 || ref.watch(bankSyncsRunningProvider) > 0,
      child: widget.child,
    ),
  );
}
