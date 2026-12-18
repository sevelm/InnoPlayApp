import 'dart:async';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'network.dart';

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
      await web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            return uri != null &&
                    uri.scheme == 'http' &&
                    uri.userInfo.isEmpty &&
                    uri.host == widget.server.url.host &&
                    uri.port == widget.server.url.port
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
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
      if (!didPop) widget.onChoose();
    },
    child: Scaffold(
      backgroundColor: const Color(0xff11151b),
      appBar: AppBar(
        toolbarHeight: 46,
        backgroundColor: const Color(0xff11151b),
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: 'Server wechseln',
          onPressed: widget.onChoose,
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
        ),
        title: Text(
          widget.server.label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          IconButton(
            tooltip: 'Neu verbinden',
            onPressed: widget.onRetry,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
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
                        onPressed: widget.onChoose,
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
