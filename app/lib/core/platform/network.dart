import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'network.g.dart';

/// What the phone knows about its network. Having one does not mean that the
/// server can be reached: only a sync tells.
class Network {
  /// Creates the reader.
  const new();

  /// Whether the phone has a network; yes when it cannot tell.
  Future<bool> isConnected() async {
    try {
      return _connected(await Connectivity().checkConnectivity());
    } on Object {
      return true;
    }
  }

  /// Whether the phone has a network, each time it leaves or joins one.
  Stream<bool> changes() => Connectivity().onConnectivityChanged
      // The first answer tells how things are, not that they changed.
      .skip(1)
      .map(_connected);

  static bool _connected(List<ConnectivityResult> networks) =>
      networks.any((network) => network != ConnectivityResult.none);
}

@Riverpod(keepAlive: true)
Network network(Ref ref) => const Network();
