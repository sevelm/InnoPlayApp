import 'dart:async';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'bonjour.dart';
import 'network.dart';
import 'player.dart';
import 'search.dart';
import 'servers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Signed iOS builds may only broadcast if their profile has Apple's grant.
  const iosBroadcast = bool.fromEnvironment('IOS_LMS_BROADCAST');
  runApp(
    InnoPlay(
      search: Search(
        storage: LocalServer(),
        finders: [
          bonjourSearch,
          if (Platform.isIOS) () => bonjourSearch(type: legacyType),
          if (!Platform.isIOS || iosBroadcast) lmsSearch,
          // Single known legacy hostname. No subnet scanning.
          () => Stream.value(Server(addressUrl('innotune.local')!)),
        ],
      ),
    ),
  );
}

class InnoPlay extends StatefulWidget {
  const InnoPlay({super.key, required this.search});
  final Search search;
  @override
  State<InnoPlay> createState() => _InnoPlayState();
}

class _InnoPlayState extends State<InnoPlay> with WidgetsBindingObserver {
  StreamSubscription<List<ConnectivityResult>>? changes;
  Timer? retry;
  bool foreground = true;
  bool reconnect = true;
  bool wasOffline = false;
  String? previous;
  Search get model => widget.search;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    model.addListener(_selected);
    model.start();
    changes = Connectivity().onConnectivityChanged.listen(
      _connection,
      onError: (_) {},
    );
  }

  void _selected() {
    if (model.active != null) reconnect = true;
  }

  void _connection(List<ConnectivityResult> links) {
    final current = (links.map((e) => e.name).toList()..sort()).join(',');
    final offline =
        links.isEmpty || links.every((e) => e == ConnectivityResult.none);
    if (current == previous) return;
    final initial = previous == null;
    previous = current;
    wasOffline = offline;
    if (!foreground || (initial && !offline)) return;
    _schedule();
  }

  void _schedule() {
    retry?.cancel();
    retry = Timer(const Duration(milliseconds: 350), () {
      if (!foreground || model.manual) return;
      if (wasOffline) {
        model.offline();
      } else {
        model.start(reconnect: reconnect);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      foreground = false;
      retry?.cancel();
      model.pause();
    } else if (state == AppLifecycleState.resumed) {
      // The local-network permission dialog can outlast the first search.
      final resume = !foreground;
      foreground = true;
      if (resume || model.active == null && !model.editing) {
        wasOffline = false;
        _schedule();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    retry?.cancel();
    changes?.cancel();
    model.removeListener(_selected);
    model.dispose();
    super.dispose();
  }

  void _choose() {
    retry?.cancel();
    reconnect = false;
    model.start(reconnect: false);
  }

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xff21599b);
    return MaterialApp(
      title: 'InnoPlay',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xfff3f6fa),
        colorScheme: ColorScheme.fromSeed(
          seedColor: blue,
        ).copyWith(primary: blue),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final server = model.active;
          if (server != null) {
            return Player(
              key: ValueKey(server.url),
              server: server,
              onChoose: _choose,
              onRetry: () => model.start(),
            );
          }
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.dark,
            child: Servers(search: model, onRefresh: _choose),
          );
        },
      ),
    );
  }
}
