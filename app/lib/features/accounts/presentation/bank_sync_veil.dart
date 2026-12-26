import 'dart:math';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bank_sync_veil.g.dart';

/// How many manual bank syncs are running; pages veil while one is.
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

/// A [RefreshIndicator] whose content is veiled while a bank sync runs; the
/// indicator itself stays sharp above the veil.
class BankSyncRefreshIndicator extends StatelessWidget {
  /// Creates the indicator.
  const new({required this.onRefresh, required this.child, super.key});

  /// Starts the sync.
  final RefreshCallback onRefresh;

  /// The page content.
  final Widget child;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: onRefresh,
    child: BankSyncVeil(child: child),
  );
}

/// Veils [child] while a manual bank sync runs: a breathing blur crossed by
/// a soft wave of light, as the figures shown are about to change. With
/// animations disabled, a still blur.
class BankSyncVeil extends ConsumerStatefulWidget {
  /// Creates the veil.
  const new({required this.child, super.key});

  /// The content to veil.
  final Widget child;

  /// Mean blur radius while a sync runs.
  static const sigma = 6.0;

  /// One wave across the page.
  static const period = Duration(milliseconds: 2400);

  @override
  ConsumerState<BankSyncVeil> createState() => _BankSyncVeilState();
}

class _BankSyncVeilState extends ConsumerState<BankSyncVeil>
    with SingleTickerProviderStateMixin {
  /// Keeps what the page holds (its scroll position, a text being typed)
  /// when the veil falls and lifts.
  final GlobalKey _content = GlobalKey();

  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: BankSyncVeil.period,
  );

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final syncing = ref.watch(bankSyncsRunningProvider) > 0;
    final still = MediaQuery.disableAnimationsOf(context);
    if (syncing && !still) {
      if (!_wave.isAnimating) _wave.repeat();
    } else if (_wave.isAnimating) {
      _wave.stop();
    }
    final color = Theme.of(context).colorScheme.primary;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: syncing ? 1 : 0),
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      child: KeyedSubtree(key: _content, child: widget.child),
      builder: (context, strength, child) => strength == 0
          ? child!
          : AnimatedBuilder(
              animation: _wave,
              child: child,
              builder: (context, child) {
                final phase = still ? 0.0 : _wave.value;
                // The blur breathes with the wave.
                final sigma =
                    strength *
                    BankSyncVeil.sigma *
                    (1 + 0.3 * sin(phase * 2 * pi));
                return Stack(
                  children: [
                    ImageFiltered(
                      imageFilter: ImageFilter.blur(
                        sigmaX: sigma,
                        sigmaY: sigma,
                      ),
                      child: child,
                    ),
                    if (!still)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _WavePainter(
                              phase: phase,
                              strength: strength,
                              color: color,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

/// Two bands of light with wavy edges sweeping down the page.
class _WavePainter extends CustomPainter {
  new({required this.phase, required this.strength, required this.color});

  final double phase;
  final double strength;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    _band(canvas, size, phase, 0.22);
    _band(canvas, size, (phase + 0.5) % 1, 0.12);
  }

  void _band(Canvas canvas, Size size, double t, double alpha) {
    final height = size.height * 0.35;
    final top = -height + t * (size.height + height);
    final amplitude = size.height * 0.04;
    final turn = t * 2 * pi;
    double edge(double x, double offset) =>
        offset + amplitude * sin(x / size.width * 2 * pi + turn);
    final path = Path()..moveTo(0, edge(0, top));
    for (var x = 0.0; x <= size.width; x += 8) {
      path.lineTo(x, edge(x, top));
    }
    for (var x = size.width; x >= 0; x -= 8) {
      path.lineTo(x, edge(x + size.width / 3, top + height));
    }
    path.close();
    final glow = color.withValues(alpha: alpha * strength);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [glow.withValues(alpha: 0), glow, glow.withValues(alpha: 0)],
      ).createShader(Rect.fromLTWH(0, top - amplitude, size.width, height));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.phase != phase || old.strength != strength || old.color != color;
}
