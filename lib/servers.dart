import 'package:flutter/material.dart';
import 'network.dart';
import 'search.dart';

const _ink = Color(0xfff3f7ff);
const _muted = Color(0xffacbfd6);
const _blue = Color(0xff91c7ff);
const _panel = Color(0xff192a41);

ThemeData innoPlayTheme() => ThemeData(
  useMaterial3: true,
  scaffoldBackgroundColor: const Color(0xff0c131e),
  colorScheme:
      ColorScheme.fromSeed(
        brightness: Brightness.dark,
        seedColor: const Color(0xff265892),
      ).copyWith(
        primary: _blue,
        secondaryContainer: const Color(0xff254467),
        onSecondaryContainer: _ink,
        surface: _panel,
      ),
  inputDecorationTheme: const InputDecorationTheme(
    border: OutlineInputBorder(),
  ),
);

String _message(Problem? problem) => switch (problem) {
  Problem.denied =>
    'Erlaube InnoPlay in den Einstellungen den Zugriff auf das lokale Netzwerk.',
  Problem.offline =>
    'Verbinde dein Handy mit dem WLAN deines InnoTune-Servers.',
  Problem.noInterface =>
    'Der Server antwortet. Die InnoPlay-Oberfläche ist noch nicht verfügbar.',
  Problem.timeout || Problem.unavailable =>
    'Der Server antwortet nicht. Prüfe die Adresse und das WLAN.',
  null =>
    'Prüfe, ob dein Handy und der Server im selben Netz sind und InnoPlay auf das lokale Netzwerk zugreifen darf.',
};

class Servers extends StatefulWidget {
  const Servers({super.key, required this.search, required this.onRefresh});
  final Search search;
  final VoidCallback onRefresh;
  @override
  State<Servers> createState() => _ServersState();
}

class _ServersState extends State<Servers> {
  final address = TextEditingController();
  bool invalid = false;

  @override
  void dispose() {
    address.dispose();
    super.dispose();
  }

  void _connect() {
    final url = addressUrl(address.text);
    setState(() => invalid = url == null);
    if (url != null && !widget.search.manual) {
      FocusScope.of(context).unfocus();
      widget.search.connect(url);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.search,
    builder: (context, _) {
      final search = widget.search;
      final results = search.servers;
      final last = search.last;
      final lastVisible = last != null && results.any(last.matches);
      final busy = search.scanning;
      final missing = !busy && results.isEmpty;
      return Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xff183961), Color(0xff101f33), Color(0xff0c131e)],
              stops: [0, .39, 1],
            ),
          ),
          child: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    22,
                    MediaQuery.sizeOf(context).height > 650 ? 44 : 18,
                    22,
                    32,
                  ),
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            gradient: const LinearGradient(
                              colors: [Color(0xff3769a4), Color(0xff154881)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                          child: Image.asset(
                            'assets/logo.png',
                            excludeFromSemantics: true,
                          ),
                        ),
                        const SizedBox(width: 13),
                        const Text(
                          'InnoPlay',
                          style: TextStyle(
                            fontSize: 26,
                            letterSpacing: -.8,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 35),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            search.editing
                                ? 'Adresse eingeben'
                                : 'Server auswählen',
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 23,
                              letterSpacing: -.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (!search.editing)
                          IconButton.filledTonal(
                            onPressed: widget.onRefresh,
                            tooltip: 'Erneut suchen',
                            icon: const Icon(Icons.refresh_rounded),
                          ),
                      ],
                    ),
                    if (!search.editing) ...[
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          busy
                              ? 'Suche im lokalen Netzwerk …'
                              : results.isEmpty
                              ? 'Kein Server gefunden'
                              : results.length == 1
                              ? '1 Server gefunden'
                              : '${results.length} Server gefunden',
                          style: const TextStyle(color: _muted, fontSize: 15),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 3,
                        child: busy
                            ? const LinearProgressIndicator(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(3),
                                ),
                              )
                            : null,
                      ),
                      const SizedBox(height: 10),
                      for (final server in results)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: _panel,
                            clipBehavior: Clip.antiAlias,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(17),
                              side: const BorderSide(color: Color(0xff324d6d)),
                            ),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xff213e61),
                                foregroundColor: _blue,
                                child: Icon(Icons.speaker_group_outlined),
                              ),
                              title: Text(
                                server.label,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 2,
                                style: const TextStyle(
                                  color: _ink,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: _ServerDetails(
                                address: server.address,
                                zones: search.zonesFor(server),
                                recent: last?.matches(server) == true,
                              ),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                color: _blue,
                              ),
                              onTap: search.manual
                                  ? null
                                  : () => search.select(server),
                            ),
                          ),
                        ),
                      if (missing)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(
                            _message(search.problem),
                            style: const TextStyle(color: _muted, height: 1.45),
                          ),
                        ),
                      if (last != null && !busy)
                        Row(
                          children: [
                            if (lastVisible)
                              const Spacer()
                            else
                              Expanded(
                                child: Text(
                                  'Zuletzt verwendet · ${last.address}',
                                  style: const TextStyle(color: _muted),
                                ),
                              ),
                            TextButton(
                              onPressed: search.forget,
                              child: Text(
                                lastVisible ? 'Server vergessen' : 'Vergessen',
                              ),
                            ),
                          ],
                        ),
                    ],
                    if (search.storageError)
                      const Text(
                        'Der letzte Server lässt sich gerade nicht speichern.',
                        style: TextStyle(color: _muted),
                      ),
                    const SizedBox(height: 16),
                    if (!search.editing)
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => invalid = false);
                          search.beginManual();
                        },
                        icon: const Icon(Icons.add_rounded),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 51),
                          side: const BorderSide(color: Color(0xff42648a)),
                        ),
                        label: const Text('Adresse manuell eingeben'),
                      )
                    else ...[
                      TextField(
                        autofocus: true,
                        controller: address,
                        autocorrect: false,
                        enableSuggestions: false,
                        readOnly: search.manual,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _connect(),
                        decoration: InputDecoration(
                          labelText: 'IP-Adresse oder lokaler Name',
                          filled: true,
                          fillColor: _panel,
                          hintText: 'z. B. innotune.local',
                          errorMaxLines: 4,
                          errorText: invalid
                              ? 'Bitte gib eine lokale IP-Adresse oder einen Namen wie innotune.local ein.'
                              : search.manualProblem == null
                              ? null
                              : _message(search.manualProblem),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 10,
                        children: [
                          TextButton(
                            onPressed: search.cancelManual,
                            child: const Text('Abbrechen'),
                          ),
                          FilledButton(
                            onPressed: search.manual ? null : _connect,
                            child: Text(
                              search.manual ? 'Verbinde …' : 'Verbinden',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _ServerDetails extends StatelessWidget {
  const _ServerDetails({
    required this.address,
    required this.zones,
    required this.recent,
  });
  final String address;
  final List<String> zones;
  final bool recent;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (zones.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            zones.take(3).join(' · ') + (zones.length > 3 ? ' …' : ''),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xffd4e5fa), height: 1.35),
          ),
        ),
      Text(address, style: const TextStyle(color: _muted)),
      if (recent)
        const Text('Zuletzt verwendet', style: TextStyle(color: _blue)),
    ],
  );
}
