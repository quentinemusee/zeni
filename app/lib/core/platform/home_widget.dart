import 'package:flutter/services.dart';
import 'package:meta/meta.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'home_widget.g.dart';

/// What the user tapped on the widget of the home screen.
@immutable
final class WidgetTap {
  /// Creates a tap.
  const new({this.spaceId, this.budgetId});

  /// The space it showed, if any.
  final String? spaceId;

  /// The budget tapped, `null` for the rest of the widget.
  final String? budgetId;
}

/// The widget of the home screen, through the channels of `HomeWidget.kt`: it
/// shows the texts the app gives it, and knows nothing else.
class HomeWidget {
  /// Creates the bridge.
  const new();

  static const _channel = MethodChannel('zeni/home_widget');
  static const _opened = EventChannel('zeni/home_widget/opened');

  /// Whether there is one on the home screen.
  Future<bool> isPlaced() async => await _call<bool>('isPlaced') ?? false;

  /// Has the phone offer to put one on the home screen. Returns whether it
  /// does: some leave it to the user.
  Future<bool> add() async => await _call<bool>('add') ?? false;

  /// Shows [content], until the next one.
  Future<void> show(String content) => _call<void>('show', content);

  /// Has [refresh] answer the widget when it needs news.
  void onRefresh(Future<void> Function() refresh) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'refresh') throw MissingPluginException();
        await refresh();
      });

  /// Tells that nothing more will come from an app that Android only started
  /// for the widget.
  Future<void> done() => _call<void>('done');

  /// What the user taps; the tap that opened the app comes first.
  Stream<WidgetTap> opened() =>
      _opened.receiveBroadcastStream().cast<Map<Object?, Object?>>().map(
        (tap) => WidgetTap(
          spaceId: tap['space'] as String?,
          budgetId: tap['budget'] as String?,
        ),
      );

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on Exception {
      return null;
    }
  }
}

@Riverpod(keepAlive: true)
HomeWidget homeWidget(Ref ref) => const HomeWidget();
