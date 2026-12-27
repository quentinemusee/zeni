import 'package:zeni/app/bootstrap.dart';
import 'package:zeni/app/home_widget_refresh.dart';

Future<void> main() => bootstrap();

/// What `WidgetRefresh.kt` runs while the app is closed.
@pragma('vm:entry-point')
Future<void> refreshHomeWidget() => refreshClosedApp();
