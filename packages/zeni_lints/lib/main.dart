import 'package:analysis_server_plugin/plugin.dart';
import 'package:analysis_server_plugin/registry.dart';
import 'package:zeni_lints/src/avoid_hardcoded_ui_strings.dart';

/// Entry point loaded by the Dart analysis server.
final plugin = ZeniLintsPlugin();

/// Project-specific lint rules for Zeni.
class ZeniLintsPlugin extends Plugin {
  @override
  String get name => 'zeni_lints';

  @override
  void register(PluginRegistry registry) {
    registry.registerWarningRule(AvoidHardcodedUiStrings());
  }
}
