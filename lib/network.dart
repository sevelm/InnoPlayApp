import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const defaultPort = 9000;
const discoveryPort = 3483;
const bonjourType = '_innotune._tcp';
const lmsQuery = 'eNAME\x00JSON\x00';
final _identity = RegExp(r'^[0-9a-f]{24}$');
final _defaultName = RegExp(
  r'^innotune(?: [0-9a-f]{6}(?: #[0-9]+)?)?$',
  caseSensitive: false,
);

/// The image's LMS UUID and library name can both be identical on two Pis.
class Server {
  const Server(this.url, {this.name = 'InnoTune', this.id});
  final Uri url;
  final String name;
  final String? id;

  String get address =>
      url.port == defaultPort ? url.host : '${url.host}:${url.port}';
  String get label => _defaultName.hasMatch(name.trim()) ? 'InnoTune' : name;

  bool matches(Server found) =>
      id != null ? found.id == id : url == found.url && found.id == null;

  String encode() => jsonEncode({'address': address, 'id': id});

  static Server? decode(String? stored) {
    if (stored == null) return null;
    try {
      final item = jsonDecode(stored);
      if (item is! Map || item['address'] is! String) return null;
      final url = addressUrl(item['address']);
      final key = item['id'];
      if (url == null ||
          (key != null && (key is! String || !_identity.hasMatch(key)))) {
        return null;
      }
      return Server(url, id: key);
    } on FormatException {
      return null;
    }
  }
}

bool isLan(InternetAddress address) {
  if (address.type != InternetAddressType.IPv4) return false;
  final b = address.rawAddress;
  return b[0] == 10 ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 169 && b[1] == 254);
}

/// Accept local IPv4 or a local host label, optionally with its LMS port.
Uri? addressUrl(String input) {
  final raw = input.trim().toLowerCase();
  final parts = RegExp(
    r'^(?:http://)?([a-z0-9.-]+)(?::([0-9]{1,5}))?(?:/(?:m/?)?)?$',
  ).firstMatch(raw);
  if (parts == null) return null;
  final host = parts[1]!;
  final port = parts[2] == null ? defaultPort : int.parse(parts[2]!);
  if (port == 0 || port > 65535) return null;
  final ip = InternetAddress.tryParse(host);
  if (ip != null) {
    if (!isLan(ip) || ip.address != host) return null;
  } else if (!RegExp(
        r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.local)?$',
      ).hasMatch(host) ||
      !host.contains(RegExp('[a-z]')) ||
      host == 'localhost') {
    return null;
  }
  return Uri(scheme: 'http', host: host, port: port, path: '/m/');
}

Future<Uri?> resolveLocal(Uri url) async {
  final literal = InternetAddress.tryParse(url.host);
  if (literal != null) return isLan(literal) ? url : null;
  if (addressUrl(url.authority) == null) return null;
  final addresses = await InternetAddress.lookup(
    url.host,
    type: InternetAddressType.IPv4,
  ).timeout(const Duration(milliseconds: 1250));
  for (final address in addresses) {
    if (isLan(address)) return url.replace(host: address.address);
  }
  return null;
}

/// LMS encodes an upper-case E followed by (four-byte tag, unsigned length, value).
Server? lmsReply(Datagram datagram) {
  final data = datagram.data;
  if (datagram.port != discoveryPort ||
      !isLan(datagram.address) ||
      data.isEmpty ||
      data.first != 69 ||
      data.length > 1450) {
    return null;
  }
  String? name;
  int? port;
  for (int i = 1; i < data.length;) {
    if (i + 5 > data.length) return null;
    final tag = String.fromCharCodes(data, i, i + 4);
    final size = data[i + 4];
    i += 5;
    if (i + size > data.length) return null;
    final value = utf8.decode(data.sublist(i, i + size), allowMalformed: true);
    if (tag == 'NAME') {
      name = value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    } else if (tag == 'JSON') {
      if (!RegExp(r'^[0-9]{1,5}$').hasMatch(value)) return null;
      port = int.tryParse(value);
    }
    i += size;
  }
  if (name == null ||
      name.isEmpty ||
      port == null ||
      port < 1 ||
      port > 65535) {
    return null;
  }
  final url = addressUrl('${datagram.address.address}:$port');
  return url == null ? null : Server(url, name: name);
}

/// The listener owns the socket. Cancelling a search also cancels pending retries.
Stream<Server> lmsSearch({InternetAddress? bindAddress}) {
  late final StreamController<Server> output;
  final timers = <Timer>[];
  RawDatagramSocket? socket;
  var stopped = false;
  void stop() {
    stopped = true;
    for (final timer in timers) {
      timer.cancel();
    }
    socket?.close();
  }

  void report(Object error) {
    if (!stopped && !output.isClosed) output.addError(error);
  }

  Future<void> start() async {
    try {
      final udp = await RawDatagramSocket.bind(
        bindAddress ?? InternetAddress.anyIPv4,
        0,
      );
      if (stopped) {
        udp.close();
        return;
      }
      socket = udp;
      udp.broadcastEnabled = true;
      udp.listen((event) {
        if (stopped || event != RawSocketEvent.read) return;
        final msg = udp.receive();
        if (msg == null) return;
        final result = lmsReply(msg);
        if (result != null) output.add(result);
      }, onError: report);
      final destination = InternetAddress('255.255.255.255');
      for (final ms in [0, 400, 1200]) {
        timers.add(
          Timer(Duration(milliseconds: ms), () {
            if (stopped) return;
            try {
              udp.send(ascii.encode(lmsQuery), destination, discoveryPort);
            } on SocketException catch (error) {
              report(error);
            }
          }),
        );
      }
      timers.add(Timer(const Duration(seconds: 3), output.close));
    } catch (error) {
      report(error);
      await output.close();
    }
  }

  output = StreamController<Server>(onListen: start, onCancel: stop);
  return output.stream;
}

enum Problem { unavailable, noInterface, denied, offline, timeout }

class ProbeFailure implements Exception {
  const ProbeFailure(this.reason);
  final Problem reason;
}

bool permissionDenied(Object error) =>
    error is SocketException &&
    [1, 13, 10013].contains(error.osError?.errorCode);

Future<String> _prefix(
  Uri url,
  int limit,
  Duration timeout, {
  String? post,
}) async {
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  Future<String> fetch() async {
    final req = post == null
        ? await client.getUrl(url)
        : await client.postUrl(url);
    req.followRedirects = false;
    if (post != null) {
      req.headers.contentType = ContentType.json;
      req.write(post);
    }
    final response = await req.close();
    if (response.statusCode != 200) {
      throw const ProbeFailure(Problem.noInterface);
    }
    final data = BytesBuilder(copy: false);
    await for (final chunk in response) {
      final remaining = limit - data.length;
      data.add(chunk.length <= remaining ? chunk : chunk.sublist(0, remaining));
      if (data.length == limit) break;
    }
    return utf8.decode(data.takeBytes(), allowMalformed: true);
  }

  try {
    return await fetch().timeout(timeout);
  } finally {
    client.close(force: true);
  }
}

// Show familiar room names first, even when LMS returns numbered amps first.
List<String> zoneNames(Object? response) {
  if (response is! Map || response['result'] is! Map) return [];
  final players = response['result']['players_loop'];
  if (players is! List) return [];
  final rooms = <String>[];
  final amps = <String>[];
  final numbered = RegExp(r'^InnoAmp[ _-]*\d+$', caseSensitive: false);
  for (final player in players) {
    if (player is! Map || player['name'] is! String) continue;
    final connected = player['connected'];
    if (connected == 0 || connected == '0' || connected == false) continue;
    final name = (player['name'] as String)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty || name.length > 100) continue;
    (numbered.hasMatch(name) ? amps : rooms).add(name);
  }
  rooms.sort();
  amps.sort();
  return [...rooms, ...amps];
}

/// Read-only LMS query, only for distinguishing multiple verified servers.
Future<List<String>> fetchZones(Uri url) async {
  final data = await _prefix(
    url.replace(path: '/jsonrpc.js'),
    128 * 1024,
    const Duration(milliseconds: 1000),
    post:
        '{"id":1,"method":"slim.request","params":["",["serverstatus",0,100]]}',
  );
  return zoneNames(jsonDecode(data));
}

Future<String?> _boardKey(Uri url) async {
  try {
    final data = jsonDecode(
      await _prefix(
        url.replace(port: 80, path: '/innoplay.json'),
        512,
        const Duration(milliseconds: 550),
      ),
    );
    if (data is Map &&
        data['product'] == 'InnoPlay' &&
        data['id'] is String &&
        _identity.hasMatch(data['id'])) {
      return data['id'];
    }
  } catch (_) {
    // All unmodified servers, including Tinkerboards, work without this file.
  }
  return null;
}

/// Only open the InnoPlay skin. Ordinary Lyrion, an error document or a captive
/// portal redirect is not sufficient. The optional key is verified over HTTP
/// independently of the DNS-SD advertisement.
Future<Server> probe(Server server) async {
  try {
    final url = await resolveLocal(server.url);
    if (url == null) throw const ProbeFailure(Problem.unavailable);
    final id = _boardKey(url);
    final page = await _prefix(url, 4096, const Duration(milliseconds: 1550));
    if (!RegExp(
      r'<title>\s*InnoPlay Mobile\s*</title>',
      caseSensitive: false,
    ).hasMatch(page)) {
      throw const ProbeFailure(Problem.noInterface);
    }
    return Server(url, name: server.name, id: await id);
  } on TimeoutException {
    throw const ProbeFailure(Problem.timeout);
  } on IOException catch (error) {
    throw ProbeFailure(
      permissionDenied(error) ? Problem.denied : Problem.unavailable,
    );
  }
}
