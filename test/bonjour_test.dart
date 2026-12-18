import 'package:bonsoir/bonsoir.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:innoplay/bonjour.dart';
import 'package:innoplay/network.dart';

void main() {
  test('Existing Avahi host names are filtered before service resolution', () {
    for (final n in [
      'innotune',
      'InnoTune-2',
      'innotune-3 [00:01:02:03:04:05]',
    ]) {
      expect(eligibleName(legacyType, n), isTrue);
    }
    for (final n in [
      'Laptop',
      'innotune-test',
      'not-innotune',
      'innotune 2',
      'innotune.local.example',
    ]) {
      expect(eligibleName(legacyType, n), isFalse);
    }
    expect(eligibleName('_other._tcp', 'innotune'), isFalse);
  });
  test(
    'A legacy workstation opens the standard LMS port and hides the MAC',
    () {
      final record = BonsoirService(
        name: 'innotune-2 [00:01:02:03:04:05]',
        type: legacyType,
        port: 9,
        hostAddresses: ['192.168.50.101', 'fe80::1', '203.0.113.11'],
      );
      final host = candidates(legacyType, record).single;
      expect(host.url, Uri.parse('http://192.168.50.101:9000/m/'));
      expect(host.name, 'InnoTune');
      expect(host.id, isNull);
      expect(candidates(legacyType, record.copyWith(name: 'Laptop')), isEmpty);
    },
  );
  test(
    'An announcement cannot redirect the app or assert identity on its own',
    () {
      final record = BonsoirService(
        name: 'InnoTune 112233',
        type: bonjourType,
        port: 9000,
        attributes: {'path': '/m/', 'id': '1234'},
        hostAddresses: ['10.1.1.3'],
      );
      expect(candidates(bonjourType, record).single.id, isNull);
      expect(candidates(bonjourType, record.copyWith(port: 9100)), isEmpty);
      expect(
        candidates(
          bonjourType,
          record.copyWith(attributes: {'path': '/admin/'}),
        ),
        isEmpty,
      );
    },
  );
}
