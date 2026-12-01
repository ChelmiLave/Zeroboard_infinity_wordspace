import 'dart:async';
import 'dart:io';

/// Tells whether the device can reach the internet. Injected so tests never
/// touch the network and so the app needs no extra plugin.
abstract interface class ConnectivityGateway {
  /// Probes the connection once.
  Future<bool> check();

  /// Emits a value each time the connection state changes.
  Stream<bool> get changes;
}

/// Real implementation: a DNS lookup, repeated while someone listens.
class DnsConnectivityGateway implements ConnectivityGateway {
  /// Creates the gateway.
  const DnsConnectivityGateway({this.interval = const Duration(seconds: 30)});

  /// Time between probes while listening.
  final Duration interval;

  @override
  Future<bool> check() async {
    try {
      final found = await InternetAddress.lookup('google.com').timeout(const Duration(seconds: 4));
      return found.isNotEmpty && found.first.rawAddress.isNotEmpty;
    } on Exception {
      return false;
    }
  }

  @override
  Stream<bool> get changes {
    Timer? timer;
    late final StreamController<bool> controller;
    var last = false;
    var probing = false;
    Future<void> probe({required bool announce}) async {
      if (probing) return;
      probing = true;
      final now = await check();
      probing = false;
      if (controller.isClosed) return;
      if (announce && now != last) controller.add(now);
      last = now;
    }

    controller = StreamController<bool>(
      onListen: () {
        unawaited(probe(announce: false));
        timer = Timer.periodic(interval, (_) => unawaited(probe(announce: true)));
      },
      onCancel: () {
        timer?.cancel();
        return controller.close();
      },
    );
    return controller.stream;
  }
}
