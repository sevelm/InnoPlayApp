import 'dart:async';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'network.dart';

// Both the menu and the connection-error dialog in the original /m/ skin
// use this link. Handle it locally, without registering an OS URL scheme.
NavigationDecision playerNavigation(
  NavigationRequest request,
  Uri server,
  VoidCallback disconnect,
) {
  final uri = Uri.tryParse(request.url);
  if (request.isMainFrame &&
      (uri?.toString() == 'innodeeplink://home' ||
          uri?.toString() == 'innodeeplink://home/')) {
    disconnect();
  }
  return uri != null &&
          uri.scheme == 'http' &&
          uri.userInfo.isEmpty &&
          uri.host == server.host &&
          uri.port == server.port
      ? NavigationDecision.navigate
      : NavigationDecision.prevent;
}

class Player extends StatefulWidget {
  const Player({
    super.key,
    required this.server,
    required this.onChoose,
    required this.onRetry,
  });
  final Server server;
  final VoidCallback onChoose;
  final VoidCallback onRetry;

  @override
  State<Player> createState() => _PlayerState();
}

class _PlayerState extends State<Player> {
  late final WebViewController web;
  Timer? deadline;
  bool loading = true;
  bool failed = false;
  bool leaving = false;

  void _disconnect() {
    if (!mounted || leaving) return;
    leaving = true;
    deadline?.cancel();
    widget.onChoose();
  }

  @override
  void initState() {
    super.initState();
    web = WebViewController();
    deadline = Timer(const Duration(seconds: 10), _fail);
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      await web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await web.setBackgroundColor(const Color(0xff11151b));
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) => mounted && !leaving
              ? playerNavigation(request, widget.server.url, _disconnect)
              : NavigationDecision.prevent,
          onPageFinished: (_) async {
            if (!mounted || failed || !loading) return;
            try {
              final title = await web.getTitle();
              if (!mounted || failed) return;
              if (title == null || !title.toLowerCase().contains('innoplay')) {
                _fail();
                return;
              }
              deadline?.cancel();
              setState(() => loading = false);
            } catch (_) {
              _fail();
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _fail();
          },
        ),
      );
      if (mounted) await web.loadRequest(widget.server.url);
    } catch (_) {
      _fail();
    }
  }

  void _fail() {
    if (!mounted || failed) return;
    deadline?.cancel();
    setState(() {
      failed = true;
      loading = false;
    });
  }

  @override
  void dispose() {
    deadline?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _disconnect();
    },
    child: Scaffold(
      backgroundColor: const Color(0xff11151b),
      body: SafeArea(
        child: failed
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Die Musiksteuerung konnte nicht geladen werden.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white, fontSize: 17),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: widget.onRetry,
                        child: const Text('Neu verbinden'),
                      ),
                      TextButton(
                        onPressed: _disconnect,
                        child: const Text(
                          'Server wechseln',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : Stack(
                children: [
                  Positioned.fill(child: WebViewWidget(controller: web)),
                  if (loading) const LinearProgressIndicator(minHeight: 3),
                ],
              ),
      ),
    ),
  );
}
