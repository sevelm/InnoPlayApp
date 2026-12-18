import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'network.dart';

abstract class RecentServer {
  Future<Server?> read();
  Future<void> write(Server? server);
}

class LocalServer implements RecentServer {
  final _prefs = SharedPreferencesAsync();
  static const _key = 'innoplay.last.server';
  @override
  Future<Server?> read() async => Server.decode(await _prefs.getString(_key));
  @override
  Future<void> write(Server? server) => server == null
      ? _prefs.remove(_key)
      : _prefs.setString(_key, server.encode());
}

typedef Finder = Stream<Server> Function();
typedef Validate = Future<Server> Function(Server);

class Search extends ChangeNotifier {
  Search({
    required this.finders,
    required this.storage,
    this.validate = probe,
    this.loadZones,
    this.window = const Duration(seconds: 3),
  });
  final List<Finder> finders;
  final RecentServer storage;
  final Validate validate;
  final Future<List<String>> Function(Uri)? loadZones;
  final _zones = <Uri, List<String>>{};
  List<String> zonesFor(Server server) => _zones[server.url] ?? const [];
  final Duration window;
  final _listeners = <StreamSubscription<Server>>[];
  final _found = <Uri, Server>{};
  final _pending = <Uri>{};
  int _run = 0;
  Timer? _timer;
  bool _disposed = false;
  bool _auto = false;
  bool _read = false;
  bool scanning = false;
  bool manual = false;
  bool editing = false;
  bool storageError = false;
  Problem? problem;
  Problem? manualProblem;
  Server? last;
  Server? active;

  List<Server> get servers =>
      _found.values.toList()..sort((a, b) => a.address.compareTo(b.address));

  void _stop() {
    _run++;
    _timer?.cancel();
    scanning = false;
    manual = false;
    _pending.clear();
    _zones.clear();
    for (final sub in _listeners) {
      unawaited(sub.cancel());
    }
    _listeners.clear();
  }

  bool _valid(int token) => !_disposed && token == _run;
  void pause() {
    _stop();
    notifyListeners();
  }

  void start({bool reconnect = true}) {
    _stop();
    final token = _run;
    _auto = reconnect && !editing;
    active = null;
    _found.clear();
    scanning = true;
    problem = manualProblem = null;
    _timer = Timer(window, () {
      if (!_valid(token)) return;
      scanning = false;
      for (final sub in _listeners) {
        unawaited(sub.cancel());
      }
      _listeners.clear();
      notifyListeners();
    });
    for (final finder in finders) {
      try {
        final sub = finder().listen(
          (s) => _check(s, token),
          onError: (Object error) {
            // A denied UDP broadcast alone does not imply Bonjour was denied.
            if (_valid(token) && error is ProbeFailure) {
              problem = error.reason;
              notifyListeners();
            }
          },
        );
        _listeners.add(sub);
      } catch (_) {
        // Keep the remaining discovery methods and manual entry available.
      }
    }
    notifyListeners();
    unawaited(_restore(token));
  }

  Future<void> _restore(int token) async {
    if (!_read) {
      try {
        final saved = await storage.read();
        if (!_valid(token)) return;
        last = saved;
      } catch (_) {
        if (!_valid(token)) return;
        storageError = true;
      }
      _read = true;
    }
    final saved = last;
    if (saved != null) {
      for (final entry in servers) {
        if (_auto && saved.matches(entry)) {
          select(entry);
          return;
        }
      }
      if (_valid(token)) unawaited(_check(saved, token));
    }
    if (_valid(token)) notifyListeners();
  }

  Future<void> _check(Server candidate, int token) async {
    if (!_valid(token) ||
        _pending.length >= 12 ||
        _found.length >= 40 ||
        _found.containsKey(candidate.url) ||
        !_pending.add(candidate.url)) {
      return;
    }
    try {
      final server = await validate(candidate);
      if (!_valid(token)) return;
      _found[server.url] = server;
      if (_auto && last?.matches(server) == true) {
        select(server);
        return;
      }
      notifyListeners();
      if (_found.length > 1 && loadZones != null && _valid(token)) {
        for (final url in _found.keys) {
          if (_zones.containsKey(url)) continue;
          _zones[url] = const [];
          unawaited(_describe(url, token));
        }
      }
    } on ProbeFailure catch (failure) {
      if (!_valid(token)) return;
      if (candidate.url.host == 'innotune.local' &&
          failure.reason != Problem.denied) {
        return;
      }
      if (failure.reason == Problem.denied ||
          problem == null ||
          failure.reason == Problem.noInterface) {
        problem = failure.reason;
      }
      notifyListeners();
    } finally {
      if (_valid(token)) _pending.remove(candidate.url);
    }
  }

  Future<void> _describe(Uri url, int token) async {
    try {
      final names = await loadZones!(url);
      if (!_valid(token) || names.isEmpty) return;
      _zones[url] = names;
      notifyListeners();
    } catch (_) {
      // An older LMS without player details remains selectable by address.
    }
  }

  void beginManual() {
    editing = true;
    _auto = false;
    manualProblem = null;
    notifyListeners();
  }

  Future<void> connect(Uri url) async {
    _stop();
    final token = _run;
    manualProblem = null;
    manual = true;
    notifyListeners();
    try {
      final server = await validate(Server(url));
      if (_valid(token)) select(server);
    } on ProbeFailure catch (failure) {
      if (!_valid(token)) return;
      manualProblem = failure.reason;
      manual = false;
      notifyListeners();
    }
  }

  void cancelManual() {
    if (manual) _stop();
    editing = false;
    manualProblem = null;
    notifyListeners();
  }

  void select(Server server) {
    _stop();
    editing = false;
    active = last = server;
    _read = true;
    unawaited(_remember(server));
    notifyListeners();
  }

  Future<void> _remember(Server? saved) async {
    try {
      await storage.write(saved);
      storageError = false;
    } catch (_) {
      storageError = true;
    }
    if (!_disposed) notifyListeners();
  }

  void forget() {
    last = null;
    _read = true;
    _auto = false;
    unawaited(_remember(null));
    notifyListeners();
  }

  void disconnect() {
    final previous = active;
    forget();
    start(reconnect: false);
    // Keep even a manually entered server available for a fresh selection.
    if (previous != null) unawaited(_check(previous, _run));
  }

  void offline() {
    _stop();
    active = null;
    _found.clear();
    problem = Problem.offline;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}
