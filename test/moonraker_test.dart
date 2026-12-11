import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_maintenance/services/moonraker.dart';

void main() {
  group('addressCandidates', () {
    test('a bare address tries Moonraker and then Fluidd', () {
      final urls = MoonrakerClient.addressCandidates('192.168.1.243')
          .map((uri) => uri.toString())
          .toList();

      expect(
        urls,
        <String>[
          'http://192.168.1.243:7125',
          'http://192.168.1.243:4408',
        ],
      );
    });

    test('an explicit port is the only candidate', () {
      final urls = MoonrakerClient.addressCandidates('http://k2.local:8080/')
          .map((uri) => uri.toString())
          .toList();

      expect(urls, <String>['http://k2.local:8080']);
    });

    test('https and a sub-path survive', () {
      final uri = MoonrakerClient.addressCandidates('https://k2.local/moonraker')
          .first;
      expect(uri.scheme, 'https');
      expect(uri.path, '/moonraker');
    });

    test('nonsense yields nothing', () {
      expect(MoonrakerClient.addressCandidates(''), isEmpty);
      expect(MoonrakerClient.addressCandidates('   '), isEmpty);
      expect(MoonrakerClient.addressCandidates('ftp://k2'), isEmpty);
      expect(MoonrakerClient.addressCandidates('http://'), isEmpty);
    });
  });

  group('MoonrakerClient', () {
    late HttpServer server;
    late Uri base;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = Uri.parse('http://127.0.0.1:${server.port}');
      server.listen((request) async {
        final response = request.response;
        final path = request.uri.path;
        if (path == '/protected/server/info') {
          if (request.headers.value('X-Api-Key') == 'secret') {
            response.write(jsonEncode(<String, Object?>{
              'result': <String, Object?>{
                'klippy_connected': true,
                'klippy_state': 'ready',
                'api_version_string': '1.0.5',
              },
            }));
          } else {
            response.statusCode = 401;
          }
        } else if (path == '/server/info') {
          response.write(jsonEncode(<String, Object?>{
            'result': <String, Object?>{
              'klippy_connected': true,
              'klippy_state': 'ready',
              'moonraker_version': '?',
              'api_version_string': '1.0.5',
            },
          }));
        } else if (path == '/printer/info') {
          response.write(jsonEncode(<String, Object?>{
            'result': <String, Object?>{
              'hostname': 'K2Plus-C8D5',
              'software_version': '09faed31-dirty',
              'state': 'ready',
            },
          }));
        } else if (path == '/server/history/totals') {
          response.write(jsonEncode(<String, Object?>{
            'result': <String, Object?>{
              'job_totals': <String, Object?>{
                'total_jobs': 2,
                'total_print_time': 50017.39417172501,
                'total_filament_used': 170621.6,
              },
            },
          }));
        } else if (path == '/server/history/list') {
          response.write(jsonEncode(<String, Object?>{
            'result': <String, Object?>{
              'count': 1,
              'jobs': <Map<String, Object?>>[
                <String, Object?>{
                  'job_id': '000000',
                  'filename': '.Lowes+Tote_gcode.3mf/Lowes+Tote_gcode_plate_1.gcode',
                  'status': 'completed',
                  'start_time': 1794530163.592571,
                  'end_time': 1794588963.553189,
                  'print_duration': 32188.563451890997,
                  'total_duration': 58800.03168258,
                  'filament_used': 111128.43822010078,
                },
              ],
            },
          }));
        } else {
          response.statusCode = 404;
        }
        await response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('info reports a ready Klipper', () async {
      final info = await MoonrakerClient(base).info();
      expect(info.ready, isTrue);
      expect(info.apiVersion, '1.0.5');
    });

    test('printer info carries the hostname', () async {
      final printer = await MoonrakerClient(base).printerInfo();
      expect(printer.hostname, 'K2Plus-C8D5');
      expect(printer.klipperVersion, '09faed31-dirty');
    });

    test('totals convert seconds into hours', () async {
      final totals = await MoonrakerClient(base).totals();
      expect(totals.jobs, 2);
      expect(totals.hours, closeTo(13.89, 0.01));
      expect(totals.filamentUsed, closeTo(170621.6, 0.1));
    });

    test('history rows arrive with epoch timestamps', () async {
      final jobs = await MoonrakerClient(base).history();
      expect(jobs, hasLength(1));

      final job = jobs.single;
      expect(job.jobId, '000000');
      expect(job.filename, endsWith('Lowes+Tote_gcode_plate_1.gcode'));
      expect(job.status, 'completed');
      expect(job.printSeconds, closeTo(32188.56, 0.01));
      expect(job.filamentUsed, closeTo(111128.44, 0.01));
      expect(
        job.endedAt!.millisecondsSinceEpoch,
        1794588963553,
      );
    });

    test('an API key is sent as X-Api-Key', () async {
      final client = MoonrakerClient(
        base.replace(path: '/protected'),
        apiKey: 'secret',
      );
      final info = await client.info();
      expect(info.ready, isTrue);
    });

    test('a protected printer explains that it needs a key', () async {
      final client = MoonrakerClient(base.replace(path: '/protected'));
      await expectLater(
        client.info(),
        throwsA(
          isA<MoonrakerException>()
              .having((e) => e.message, 'message', contains('API key'))
              .having((e) => e.isRefusal, 'isRefusal', isTrue),
        ),
      );
    });

    test('a wrong key is reported as refused', () async {
      final client = MoonrakerClient(
        base.replace(path: '/protected'),
        apiKey: 'wrong',
      );
      await expectLater(
        client.info(),
        throwsA(
          isA<MoonrakerException>()
              .having((e) => e.message, 'message', contains('refused'))
              .having((e) => e.isRefusal, 'isRefusal', isTrue),
        ),
      );
    });

    test('connect carries the key and stops at a refusal', () async {
      final address = 'http://127.0.0.1:${server.port}/protected';

      await expectLater(
        MoonrakerClient.connect(address),
        throwsA(isA<MoonrakerException>()),
      );

      final client = await MoonrakerClient.connect(address, apiKey: 'secret');
      expect(client.base.path, '/protected');
    });

    test('an HTTP error becomes a readable exception', () async {
      final client = MoonrakerClient(base.replace(path: '/nope'));
      expect(client.info(), throwsA(isA<MoonrakerException>()));
    });

    test('a closed port becomes a readable exception', () async {
      expect(
        MoonrakerClient.connect('127.0.0.1:1'),
        throwsA(isA<MoonrakerException>()),
      );
    });
  });
}
