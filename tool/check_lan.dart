// Read-only live test. Only validate the named servers.
import 'dart:async';
import 'dart:io';
import 'package:innoplay/network.dart';

Future<void> main(List<String> args) async {
  final expected = <Uri>{};
  for (final arg in args) {
    final url = addressUrl(arg);
    if (url == null || InternetAddress.tryParse(url.host) == null) {
      throw ArgumentError('Bitte lokale IPv4-Adressen angeben.');
    }
    expected.add(url);
  }
  if (expected.isEmpty) throw ArgumentError('Lokale Zieladressen fehlen.');
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  final bind = interfaces
      .expand((i) => i.addresses)
      .where(
        (ip) =>
            ip.address.split('.').take(3).join('.') ==
            expected.first.host.split('.').take(3).join('.'),
      )
      .firstOrNull;
  final seen = <Uri>{};
  final ok = <Uri>{};
  final clock = Stopwatch()..start();
  final finished = Completer<void>();
  late final StreamSubscription<Server> sub;
  sub = lmsSearch(bindAddress: bind).listen((server) async {
    if (!expected.contains(server.url) || !seen.add(server.url)) return;
    try {
      final result = await probe(server);
      stdout.writeln(
        '${result.address} OK ${clock.elapsedMilliseconds} ms, Gerätekennung ${result.id != null}',
      );
      ok.add(result.url);
      if (ok.length == expected.length && !finished.isCompleted) {
        finished.complete();
      }
    } catch (e) {
      stderr.writeln('${server.url.host} Fehler $e');
    }
  }, onError: (Object error) => stderr.writeln(error));
  await finished.future.timeout(const Duration(seconds: 5), onTimeout: () {});
  await sub.cancel();
  if (ok.length > 1) {
    await Future.wait(
      ok.map((uri) async {
        final names = await fetchZones(uri);
        stdout.writeln(
          '${uri.host} · ${names.length} Zonen · ${names.take(3).join(" / ")}',
        );
      }),
    );
  }
  if (ok.length != expected.length) {
    stderr.writeln(
      'Nicht gefunden: ${expected.difference(ok).map((u) => u.host).join(", ")}',
    );
    exitCode = 1;
  }
}
