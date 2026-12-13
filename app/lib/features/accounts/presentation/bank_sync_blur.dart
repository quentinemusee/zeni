import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_sync_blur.g.dart';

/// How many manual bank syncs are running; amounts blur while one is.
@Riverpod(keepAlive: true)
class BankSyncsRunning extends _$BankSyncsRunning {
  @override
  int build() => 0;

  /// Runs [sync], counted as running until it ends.
  Future<T> track<T>(Future<T> Function() sync) async {
    state++;
    try {
      return await sync();
    } finally {
      if (ref.mounted) state--;
    }
  }
}

/// Blurs [child] while a manual bank sync runs: the figures shown are about
/// to change.
class BankSyncBlur extends ConsumerWidget {
  /// Creates the blur.
  const new({required this.child, super.key});

  /// The figures to blur.
  final Widget child;

  /// Blur radius while a sync runs.
  static const sigma = 5.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncing = ref.watch(bankSyncsRunningProvider) > 0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: syncing ? sigma : 0),
      duration: const Duration(milliseconds: 250),
      builder: (context, value, child) => value == 0
          ? child!
          : ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: value, sigmaY: value),
              child: child,
            ),
      child: child,
    );
  }
}
