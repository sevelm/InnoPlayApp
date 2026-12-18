import 'dart:async';
import 'dart:io';
import 'package:bonsoir/bonsoir.dart';
import 'network.dart';

const legacyType = '_workstation._tcp';
final _innotuneLabel = RegExp(
  r'^innotune(?:-[0-9]+)?(?: \[(?:[a-f0-9]{2}:){5}[a-f0-9]{2}\])?$',
  caseSensitive: false,
);

/// Older Avahi installations advertise a workstation rather than an app.
/// Filter before resolution. The workstation port (usually 9) is never used.
bool eligibleName(String type, String name) =>
    type == bonjourType ||
    (type == legacyType && _innotuneLabel.hasMatch(name));

Iterable<Server> candidates(String type, BonsoirService service) sync* {
  if (!eligibleName(type, service.name)) return;
  final legacy = type == legacyType;
  if (!legacy &&
      (service.port != defaultPort ||
          (service.attributes['path'] ?? '/m/') != '/m/')) {
    return;
  }
  for (final host in service.hostAddresses) {
    final ip = InternetAddress.tryParse(host);
    if (ip == null || !isLan(ip)) continue;
    final url = addressUrl(host);
    if (url != null) {
      yield Server(url, name: legacy ? 'InnoTune' : service.name);
    }
  }
}

/// Uses Apple's NWBrowser / Android NSD, including when raw broadcasts are unavailable.
Stream<Server> bonjourSearch({String type = bonjourType}) {
  final search = BonsoirDiscovery(type: type, printLogs: false);
  late final StreamController<Server> out;
  StreamSubscription<BonsoirDiscoveryEvent>? events;
  var cancelled = false;

  void report(Object e) {
    if (!cancelled) out.addError(e);
  }

  void add(BonsoirService service) {
    if (cancelled) return;
    for (final server in candidates(type, service)) {
      out.add(server);
    }
  }

  Future<void> start() async {
    try {
      await search.initialize();
      if (cancelled) {
        await search.stop();
        return;
      }
      events = search.eventStream!.listen((event) {
        if (cancelled) return;
        if (event is BonsoirDiscoveryServiceFoundEvent) {
          if (!eligibleName(type, event.service.name)) return;
          if (event.service.hostAddresses.isNotEmpty) {
            add(event.service);
          } else {
            unawaited(
              event.service.resolve(search.serviceResolver).catchError(report),
            );
          }
        } else if (event is BonsoirDiscoveryServiceResolvedEvent) {
          add(event.service);
        } else if (event is BonsoirDiscoveryServiceUpdatedEvent) {
          add(event.service);
        }
      }, onError: report);
      await search.start();
    } catch (e) {
      report(e);
    }
  }

  Future<void> stop() async {
    cancelled = true;
    try {
      if (search.isReady) await search.stop();
    } catch (_) {
      // The OS may already have torn down discovery during a network change.
    } finally {
      await events?.cancel();
    }
  }

  out = StreamController<Server>(onListen: start, onCancel: stop);
  return out.stream;
}
