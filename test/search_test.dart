import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:innoplay/network.dart';
import 'package:innoplay/search.dart';
import 'package:innoplay/servers.dart';
import 'package:innoplay/player.dart';
import 'package:webview_flutter/webview_flutter.dart';

class Memory implements RecentServer {
  Memory([this.cached]);
  Server? cached;
  @override
  Future<Server?> read() async => cached;
  @override
  Future<void> write(Server? server) async {
    cached = server;
  }
}

final a = Server(addressUrl('192.168.50.101')!, name: 'innotune');
final b = Server(
  addressUrl('192.168.50.102')!,
  name: 'innotune',
  id: '112233445566112233445566',
);
Future<Server> echo(Server s) async => s;
Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'Disconnect from the web menu clears auto-connect, even after restart',
    () async {
      final memory = Memory(b);
      final s = Search(finders: [], storage: memory, validate: echo);
      addTearDown(s.dispose);
      s.start();
      await flush();
      expect(s.active, b);
      final decision = playerNavigation(
        const NavigationRequest(url: 'innodeeplink://home', isMainFrame: true),
        b.url,
        s.disconnect,
      );
      expect(decision, NavigationDecision.prevent);
      await flush();
      expect(s.active, isNull);
      expect(s.servers.single, b);
      expect(memory.cached, isNull);
      final restarted = Search(
        finders: [() => Stream.value(b)],
        storage: memory,
        validate: echo,
      );
      addTearDown(restarted.dispose);
      restarted.start();
      await flush();
      expect(restarted.active, isNull);
      expect(restarted.servers.single, b);
    },
  );

  test('Only the original top-level link disconnects the music controller', () {
    var disconnects = 0;
    NavigationDecision visit(String url, {bool main = true}) =>
        playerNavigation(
          NavigationRequest(url: url, isMainFrame: main),
          a.url,
          () => disconnects++,
        );
    expect(visit(a.url.toString()), NavigationDecision.navigate);
    expect(visit(b.url.toString()), NavigationDecision.prevent);
    expect(
      visit('innodeeplink://home', main: false),
      NavigationDecision.prevent,
    );
    expect(visit('innodeeplink://home.evil'), NavigationDecision.prevent);
    expect(visit('innodeeplink://home/extra'), NavigationDecision.prevent);
    expect(visit('https://example.com'), NavigationDecision.prevent);
    expect(disconnects, 0);
    expect(visit('innodeeplink://home/'), NavigationDecision.prevent);
    expect(disconnects, 1);
  });

  test(
    'An amp-only rack is excluded and a single LMS needs no extra request',
    () async {
      var calls = 0;
      final s = Search(
        finders: [
          () => Stream.fromIterable([a, b, a]),
        ],
        storage: Memory(),
        validate: (v) async =>
            v == b ? throw const ProbeFailure(Problem.unavailable) : v,
        loadZones: (url) async {
          calls++;
          return [];
        },
      );
      addTearDown(s.dispose);
      s.start();
      await flush();
      expect(s.servers, [a]);
      expect(calls, 0);
    },
  );

  test(
    'Delayed zone details never block selection or leak into later searches',
    () async {
      final delayed = Completer<List<String>>();
      final calls = <Uri>[];
      final s = Search(
        finders: [
          () => Stream.fromIterable([a, b, a]),
        ],
        storage: Memory(),
        validate: echo,
        loadZones: (url) async {
          calls.add(url);
          if (url == a.url) return delayed.future;
          throw const FormatException();
        },
      );
      addTearDown(s.dispose);
      s.start();
      await flush();
      expect(calls, [a.url, b.url]);
      expect(s.servers, [a, b]);
      s.select(a);
      delayed.complete(['Küche']);
      await flush();
      expect(s.zonesFor(a), isEmpty);
      expect(s.active, a);
    },
  );

  testWidgets(
    'Dark selector shows room names and addresses, hides board codes',
    (tester) async {
      tester.view.physicalSize = const Size(320, 650);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final rack = Server(b.url, name: 'InnoTune 445566', id: b.id);
      final s = Search(
        finders: [
          () => Stream.fromIterable([a, rack]),
        ],
        storage: Memory(),
        validate: echo,
        loadZones: (url) async =>
            url == a.url ? ['Küche', 'Bad'] : ['Werkstatt'],
      );
      addTearDown(s.dispose);
      s.start();
      await tester.pumpWidget(
        MaterialApp(
          theme: innoPlayTheme(),
          home: Servers(search: s, onRefresh: s.start),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(
        Theme.of(tester.element(find.byType(Servers))).brightness,
        Brightness.dark,
      );
      expect(find.text('InnoTune'), findsNWidgets(2));
      expect(find.textContaining('445566'), findsNothing);
      expect(find.text('Küche · Bad'), findsOneWidget);
      expect(find.text('Werkstatt'), findsOneWidget);
      expect(find.text(b.address), findsOneWidget);
      await tester.tap(find.text('Werkstatt'));
      expect(s.active, rack);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'Two Pis with the same LMS name appear once each, before timeout',
    () async {
      final s = Search(
        finders: [
          () => Stream.fromIterable([a, b, a]),
          () => Stream.value(b),
        ],
        storage: Memory(),
        validate: echo,
      );
      addTearDown(s.dispose);
      s.start();
      await flush();
      expect(s.servers.map((el) => el.address), [a.address, b.address]);
      expect(s.scanning, isTrue);
      expect(s.active, isNull);
    },
  );

  test(
    'The saved Pi follows DHCP and the replacement at the old address is never opened',
    () async {
      final replacement = Server(b.url, id: '999999999999999999999999');
      final moved = Server(addressUrl('192.168.50.103')!, id: b.id);
      final memory = Memory(b);
      final input = StreamController<Server>();
      final s = Search(
        finders: [() => input.stream],
        storage: memory,
        validate: (v) async => v.url == b.url ? replacement : moved,
      );
      addTearDown(s.dispose);
      s.start();
      await flush();
      expect(s.active, isNull);
      input.add(moved);
      await flush();
      expect(s.active, moved);
      expect(memory.cached!.url, moved.url);
      expect(input.hasListener, isFalse);
    },
  );

  test(
    'A legacy server connects by saved address even when DNS-SD fails',
    () async {
      final s = Search(
        finders: [() => Stream.error(Exception('offline'))],
        storage: Memory(a),
        validate: echo,
      );
      addTearDown(s.dispose);
      s.start();
      await flush();
      expect(s.active, a);
      s.start(reconnect: false);
      await flush();
      expect(s.active, isNull);
      expect(s.servers.single, a);
      s.forget();
      await flush();
      expect(s.last, isNull);
    },
  );

  test('Cancelled scans cannot overwrite a manual choice', () async {
    final delayed = Completer<Server>();
    final s = Search(
      finders: [],
      storage: Memory(a),
      validate: (v) => v.url == a.url ? delayed.future : Future.value(b),
    );
    addTearDown(s.dispose);
    s.start();
    await flush();
    s.beginManual();
    await s.connect(b.url);
    delayed.complete(a);
    await flush();
    expect(s.active, b);
    expect(s.last, b);
  });

  test(
    'A user typing an address keeps control during automatic reconnect',
    () async {
      final s = Search(finders: [], storage: Memory(a), validate: echo);
      addTearDown(s.dispose);
      s.start();
      s.beginManual();
      await flush();
      expect(s.active, isNull);
      expect(s.servers.single, a);
      s.cancelManual();
      s.offline();
      expect(s.servers, isEmpty);
      expect(s.problem, Problem.offline);
    },
  );

  testWidgets(
    'Server chooser identifies the last server once and can forget it',
    (tester) async {
      final memory = Memory(b);
      final s = Search(
        finders: [
          () => Stream.fromIterable([a, b]),
        ],
        storage: memory,
        validate: echo,
      );
      addTearDown(s.dispose);
      s.start(reconnect: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Servers(search: s, onRefresh: s.start),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('2 Server gefunden'), findsOneWidget);
      expect(find.textContaining(b.address), findsOneWidget);
      expect(find.textContaining('Zuletzt verwendet'), findsOneWidget);
      await tester.tap(find.text('Server vergessen'));
      await tester.pump();
      expect(memory.cached, isNull);
      expect(find.textContaining('Zuletzt verwendet'), findsNothing);
      expect(find.text(b.address), findsOneWidget);
      expect(s.active, isNull);
    },
  );

  testWidgets(
    'No long wait, useful manual errors and a retry on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = Search(
        finders: [],
        storage: Memory(),
        validate: (s) async => throw const ProbeFailure(Problem.noInterface),
      );
      addTearDown(s.dispose);
      s.start();
      await tester.pumpWidget(
        MaterialApp(
          home: Servers(search: s, onRefresh: s.start),
        ),
      );
      expect(find.text('Adresse manuell eingeben'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Kein Server gefunden'), findsOneWidget);
      await tester.tap(find.text('Adresse manuell eingeben'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'example.com');
      await tester.tap(find.text('Verbinden'));
      await tester.pump();
      expect(find.textContaining('Bitte gib eine lokale'), findsOneWidget);
      await tester.enterText(find.byType(TextField), a.address);
      await tester.ensureVisible(find.text('Verbinden'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verbinden'));
      await tester.pump();
      expect(find.textContaining('InnoPlay-Oberfläche'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
