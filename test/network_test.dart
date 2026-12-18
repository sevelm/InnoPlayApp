import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:innoplay/network.dart';

Datagram packet(
  String bytes, {
  String host = '192.168.50.101',
  int port = 3483,
}) => Datagram(
  Uint8List.fromList(utf8.encode(bytes)),
  InternetAddress(host),
  port,
);

void main() {
  test('Only connected zones, room names before default amp labels', () {
    expect(
      zoneNames({
        'result': {
          'players_loop': [
            {'name': 'InnoAmp 08', 'connected': 1},
            {'name': 'Bad  OG', 'connected': '1'},
            {'name': 'offline', 'connected': 0},
            {'name': 'offline', 'connected': '0'},
            {'name': '  '},
            {'name': 123},
            null,
            {'name': 'Büro'},
          ],
        },
      }),
      ['Bad OG', 'Büro', 'InnoAmp 08'],
    );
    expect(zoneNames({'result': {}}), isEmpty);
    expect(
      Server(addressUrl('10.0.0.7')!, name: 'Haus West').label,
      'Haus West',
    );
  });

  test('LMS 8.4 / 9.1 discovery request and real reply', () {
    expect(ascii.encode(lmsQuery), [101, 78, 65, 77, 69, 0, 74, 83, 79, 78, 0]);
    final result = lmsReply(packet('ENAME\x08innotuneJSON\x049000'))!;
    expect(result.name, 'innotune');
    expect(result.url.toString(), 'http://192.168.50.101:9000/m/');
    expect(
      lmsReply(packet('EJSON\x049001VERS\x019NAME\x03LMS'))!.url.port,
      9001,
    );
  });

  test('Reject polls, unrelated packets and invalid or incomplete fields', () {
    const valid = 'ENAME\x08innotuneJSON\x049000';
    for (final msg in [
      '',
      'HELO',
      lmsQuery,
      'E',
      'ENAME\x08x',
      'ENAME\x01aJSON\x040000',
      'ENAME\x01aJSON\x05'
          '65536',
      'ENAME\x01xJSON\x02xx',
      '${valid}X',
    ]) {
      expect(lmsReply(packet(msg)), isNull, reason: msg);
    }
    for (int i = 0; i < valid.length; i++) {
      expect(lmsReply(packet(valid.substring(0, i))), isNull);
    }
    expect(lmsReply(packet(valid, port: 1000)), isNull);
    expect(lmsReply(packet(valid, host: '203.0.113.1')), isNull);
  });

  test(
    'Manual entry accepts LAN addresses and local names and preserves port',
    () {
      for (final address in [
        '192.168.50.102',
        '192.168.50.102/',
        'http://192.168.50.102:9000/m/',
        '192.168.50.102/m',
      ]) {
        expect(addressUrl(address), Uri.parse('http://192.168.50.102:9000/m/'));
      }
      expect(addressUrl(' InnoTune-2.LOCAL:9001 ')?.host, 'innotune-2.local');
      expect(addressUrl('172.16.0.1:9001')?.port, 9001);
      expect(addressUrl('10.0.0.9')?.port, 9000);
      for (final address in [
        '',
        '8.8.8.8',
        '172.32.0.1',
        'localhost',
        'example.com',
        '192.168.0.1:0',
        '127.0.0.1',
        '192.168.50.102@evil.local',
        '192.168.50.102?next=x',
        'http://192.168.50.102/api/tts',
        '192.168.50.102:65536',
        'javascript:abc',
        '192.168.0.999',
      ]) {
        expect(addressUrl(address), isNull, reason: address);
      }
    },
  );

  test('Stored server is parsed defensively', () {
    const key = 'abcdef012345abcdef012345';
    final a = Server(addressUrl('192.168.50.102')!, id: key);
    expect(Server.decode(a.encode())!.matches(a), isTrue);
    for (final input in [
      null,
      '',
      '{',
      '42',
      '{"address":12}',
      '{"address":"192.168.50.101","id":"bad"}',
    ]) {
      expect(Server.decode(input), isNull);
    }
  });
}
