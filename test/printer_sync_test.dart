import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printer_maintenance/data/database.dart';
import 'package:printer_maintenance/data/models.dart';
import 'package:printer_maintenance/data/repositories.dart';
import 'package:printer_maintenance/services/moonraker.dart';
import 'package:printer_maintenance/services/printer_sync.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

/// A Moonraker instance on the loopback interface, carrying the K2's real
/// figures.
class _FakeMoonraker {
  _FakeMoonraker._(this._server);

  static const double printSeconds = 50017.39417172501;

  final HttpServer _server;
  int requests = 0;

  /// When set, every request must carry it as `X-Api-Key`.
  String? requiredKey;
  String? lastKey;

  /// What the fake reports as its remembered history total. Tests change this
  /// and [historyOverride] to simulate a factory reset or cleared history.
  double totalSeconds = printSeconds;
  List<Map<String, Object?>>? historyOverride;

  static final List<Map<String, Object?>> defaultHistory =
      <Map<String, Object?>>[
    <String, Object?>{
      'job_id': '000001',
      'filename': '.Lowes+Tote_gcode.3mf/Lowes+Tote_gcode_plate_2.gcode',
      'status': 'completed',
      'start_time': 1794618445.9135466,
      'end_time': 1794661593.0949185,
      'print_duration': 17828.83071983402,
      'total_duration': 43147.42549686601,
      'filament_used': 59493.16577954833,
    },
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
  ];

  static Future<_FakeMoonraker> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeMoonraker._(server);
    server.listen(fake._handle);
    return fake;
  }

  String get address => '127.0.0.1:${_server.port}';

  Uri get base => Uri.parse('http://$address');

  Future<void> stop() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    requests++;
    lastKey = request.headers.value('X-Api-Key');
    final path = request.uri.path;
    Map<String, Object?>? body;

    if (requiredKey != null && lastKey != requiredKey) {
      request.response.statusCode = 401;
      await request.response.close();
      return;
    }

    if (path == '/server/info') {
      body = <String, Object?>{
        'result': <String, Object?>{
          'klippy_connected': true,
          'klippy_state': 'ready',
          'api_version_string': '1.0.5',
        },
      };
    } else if (path == '/server/history/totals') {
      final history = historyOverride ?? defaultHistory;
      body = <String, Object?>{
        'result': <String, Object?>{
          'job_totals': <String, Object?>{
            'total_jobs': history.length,
            'total_print_time': totalSeconds,
            'total_filament_used': 170621.6,
          },
        },
      };
    } else if (path == '/server/history/list') {
      final history = historyOverride ?? defaultHistory;
      body = <String, Object?>{
        'result': <String, Object?>{
          'count': history.length,
          'jobs': history,
        },
      };
    } else if (path == '/printer/info') {
      body = <String, Object?>{
        'result': <String, Object?>{
          'hostname': 'K2Plus-C8D5',
          'software_version': '09faed31-dirty',
          'state': 'ready',
        },
      };
    }

    if (body == null) {
      request.response.statusCode = 404;
    } else {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
    }
    await request.response.close();
  }
}

void main() {
  late Directory tempDir;
  late _FakeMoonraker printer;
  late PrinterRepository printers;
  late PrintJobRepository jobs;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('printer_sync_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    printers = PrinterRepository();
    jobs = PrintJobRepository();
    await AppDatabase.instance.database;
  });

  tearDownAll(() async {
    await AppDatabase.resetForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  setUp(() async {
    printer = await _FakeMoonraker.start();
    for (final existing in await printers.all(includeArchived: true)) {
      await printers.delete(existing.id!);
    }
  });

  tearDown(() async {
    await printer.stop();
  });

  Future<Printer> seededPrinter({double hours = 5, String? apiKey}) async {
    final id = await printers.insert(Printer(
      name: 'K2 Plus',
      totalPrintHours: hours,
      moonrakerUrl: 'http://${printer.address}',
      moonrakerApiKey: apiKey,
      createdAt: DateTime(2026, 1, 1),
    ));
    return (await printers.byId(id))!;
  }

  test('a sync records the jobs and raises the odometer', () async {
    final subject = await seededPrinter(hours: 5);
    final outcome = await PrinterSyncService().sync(subject);

    expect(outcome.newJobs, 2);
    expect(outcome.jobCount, 2);
    expect(outcome.odometerMoved, isTrue);
    expect(outcome.hours, closeTo(13.89, 0.01));

    final stored = await jobs.forPrinter(subject.id!);
    expect(stored, hasLength(2));
    expect(stored.first.displayName, 'Lowes+Tote_gcode_plate_2.gcode');
    expect(stored.first.filamentUsed, closeTo(59493.17, 0.01));
    expect(stored.last.printDuration, closeTo(32188.56, 0.01));
  });

  test('the odometer never moves backwards', () async {
    final subject = await seededPrinter(hours: 500);
    final outcome = await PrinterSyncService().sync(subject);

    expect(outcome.odometerMoved, isFalse);
    expect(outcome.hours, 500);
    expect((await printers.byId(subject.id!))!.totalPrintHours, 500);
  });

  test('a second sync updates rather than duplicates', () async {
    final subject = await seededPrinter();
    await PrinterSyncService().sync(subject);
    final again = await PrinterSyncService().sync(
      (await printers.byId(subject.id!))!,
    );

    expect(again.newJobs, 0);
    expect(again.jobCount, 2);
    expect(await jobs.forPrinter(subject.id!), hasLength(2));
  });

  test('the address that answered is remembered, with its timestamp', () async {
    final subject = await seededPrinter();
    await PrinterSyncService().sync(subject);

    final refreshed = (await printers.byId(subject.id!))!;
    expect(refreshed.moonrakerUrl, printer.base.toString());
    expect(refreshed.lastSyncedAt, isNotNull);
  });

  test('a printer without an address is refused, not attempted', () async {
    final id = await printers.insert(Printer(
      name: 'Manual only',
      createdAt: DateTime(2026, 1, 1),
    ));
    final subject = (await printers.byId(id))!;

    expect(
      () => PrinterSyncService().sync(subject),
      throwsA(isA<MoonrakerException>()),
    );
    expect(printer.requests, 0);
  });

  test('a failure is reported and changes nothing', () async {
    final id = await printers.insert(Printer(
      name: 'Offline',
      totalPrintHours: 42,
      moonrakerUrl: 'http://127.0.0.1:1',
      createdAt: DateTime(2026, 1, 1),
    ));
    final subject = (await printers.byId(id))!;

    await expectLater(
      PrinterSyncService().sync(subject),
      throwsA(isA<MoonrakerException>()),
    );
    final unchanged = (await printers.byId(id))!;
    expect(unchanged.totalPrintHours, 42);
    expect(unchanged.lastSyncedAt, isNull);
    expect(await jobs.forPrinter(id), isEmpty);
  });

  test('a stored API key is sent with every request', () async {
    printer.requiredKey = 'letmein';
    final subject = await seededPrinter(apiKey: 'letmein');

    final outcome = await PrinterSyncService().sync(subject);

    expect(outcome.newJobs, 2);
    expect(printer.lastKey, 'letmein');
  });

  test('a printer that wants a key says so instead of failing silently', () async {
    printer.requiredKey = 'letmein';
    final subject = await seededPrinter();

    await expectLater(
      PrinterSyncService().sync(subject),
      throwsA(
        isA<MoonrakerException>()
            .having((e) => e.message, 'message', contains('API key')),
      ),
    );
  });

  test('disconnecting forgets the mirror but keeps the odometer', () async {
    final subject = await seededPrinter();
    final sync = PrinterSyncService();
    await sync.sync(subject);

    final refreshed = (await printers.byId(subject.id!))!;
    await sync.disconnect(refreshed);

    final after = (await printers.byId(subject.id!))!;
    expect(after.moonrakerUrl, isNull);
    expect(after.moonrakerApiKey, isNull);
    expect(after.lastSyncedAt, isNull);
    expect(after.totalPrintHours, closeTo(13.89, 0.01));
    expect(await jobs.forPrinter(subject.id!), isEmpty);
  });
  test('a first sync offers to raise hour tasks marked done at the old odometer',
      () async {
    final printersRepo = PrinterRepository();
    final tasks = TaskRepository();
    final subject = await seededPrinter(hours: 0);
    final defs = await tasks.definitions();
    final fansId = await tasks.assign(
      printerId: subject.id!,
      taskId: defs.firstWhere((d) => d.name == 'Fans').id!,
      intervalHours: 100,
    );
    final beltsId = await tasks.assign(
      printerId: subject.id!,
      taskId: defs.firstWhere((d) => d.name == 'Belts').id!,
      intervalMonths: 6,
    );
    final doneAt = DateTime.now().subtract(const Duration(hours: 1));
    await tasks.markDone(
      printerTaskId: fansId,
      performedAt: doneAt,
      hoursAtService: 0,
    );
    await tasks.markDone(
      printerTaskId: beltsId,
      performedAt: doneAt,
      hoursAtService: 0,
    );

    final outcome = await PrinterSyncService().sync(subject);

    expect(outcome.odometerMoved, isTrue);
    expect(outcome.staleBaselines.map((s) => s.taskName), <String>['Fans']);
    expect(outcome.staleBaselines.single.lastDoneHours, 0);

    await PrinterSyncService()
        .applyBaselineHours(outcome.staleBaselines, outcome.hours);
    final updated = await tasks.schedulesFor(subject.id!);
    final fans = updated.firstWhere((s) => s.taskName == 'Fans');
    final belts = updated.firstWhere((s) => s.taskName == 'Belts');
    expect(fans.lastDoneHours, closeTo(13.89, 0.01));
    expect(fans.lastDoneAt, doneAt);
    expect(belts.lastDoneHours, 0);
    // The offer does not come back on the next sync.
    final again = await PrinterSyncService().sync(
      (await printersRepo.byId(subject.id!))!,
    );
    expect(again.staleBaselines, isEmpty);
  });

  test('a later sync does not offer tasks marked at the current odometer',
      () async {
    final subject = await seededPrinter(hours: 0);
    await PrinterSyncService().sync(subject);
    final refreshed = (await printers.byId(subject.id!))!;
    final tasks = TaskRepository();
    final defs = await tasks.definitions();
    final fansId = await tasks.assign(
      printerId: refreshed.id!,
      taskId: defs.firstWhere((d) => d.name == 'Fans').id!,
      intervalHours: 100,
    );
    await tasks.markDone(
      printerTaskId: fansId,
      performedAt: DateTime.now(),
      hoursAtService: refreshed.totalPrintHours,
    );

    final again = await PrinterSyncService().sync(
      (await printers.byId(subject.id!))!,
    );

    expect(again.staleBaselines, isEmpty);
  });

  test('a reset printer keeps old prints when Moonraker reuses job ids',
      () async {
    final sync = PrinterSyncService();
    final subject = await seededPrinter(hours: 500);
    final first = await sync.sync(subject);
    expect(first.newJobs, 2);
    expect(first.archivedJobs, 0);
    expect(await jobs.forPrinter(subject.id!), hasLength(2));

    // History cleared to nothing: old mirrored prints stay.
    printer.totalSeconds = 0;
    printer.historyOverride = <Map<String, Object?>>[];
    final cleared = await sync.sync((await printers.byId(subject.id!))!);
    expect(cleared.newJobs, 0);
    expect(cleared.archivedJobs, 0);
    expect(cleared.odometerMoved, isFalse);
    expect(cleared.hours, 500);
    expect(await jobs.forPrinter(subject.id!), hasLength(2));

    // The first print after the reset reuses 000001 for a different job.
    printer.totalSeconds = 3600;
    printer.historyOverride = <Map<String, Object?>>[
      <String, Object?>{
        'job_id': '000001',
        'filename': 'after_reset.gcode',
        'status': 'completed',
        'start_time': 1795000000.0,
        'end_time': 1795003500.0,
        'print_duration': 3200.0,
        'total_duration': 3500.0,
        'filament_used': 1200.0,
      },
    ];
    final reset = await sync.sync((await printers.byId(subject.id!))!);

    expect(reset.newJobs, 1);
    expect(reset.archivedJobs, 1);
    expect(reset.odometerMoved, isFalse);
    expect(reset.hours, 500);
    expect(reset.summary, contains('older prints kept after a printer reset'));

    final stored = await jobs.forPrinter(subject.id!);
    expect(stored, hasLength(3));
    expect(stored.where((job) => job.displayName == 'after_reset.gcode'),
        hasLength(1));
    expect(
      stored.where(
        (job) => job.displayName == 'Lowes+Tote_gcode_plate_2.gcode',
      ),
      hasLength(1),
    );
    expect(
      stored
          .firstWhere(
            (job) => job.displayName == 'Lowes+Tote_gcode_plate_2.gcode',
          )
          .jobId,
      startsWith('000001~old~'),
    );
    expect(
      stored
          .firstWhere(
            (job) => job.displayName == 'Lowes+Tote_gcode_plate_1.gcode',
          )
          .jobId,
      '000000',
    );

    // Repeated syncs update the new print; they do not archive it again.
    final repeat = await sync.sync((await printers.byId(subject.id!))!);
    expect(repeat.newJobs, 0);
    expect(repeat.archivedJobs, 0);
    expect(await jobs.forPrinter(subject.id!), hasLength(3));
  });

  test('a reused id for the same filename still counts as a new print',
      () async {
    final subject = await seededPrinter(hours: 10);
    await jobs.upsertAll(subject.id!, <PrintJob>[
      PrintJob(
        printerId: subject.id!,
        jobId: '000001',
        filename: 'benchy.gcode',
        status: 'completed',
        startedAt: DateTime.utc(2026, 12, 1, 10),
        endedAt: DateTime.utc(2026, 12, 1, 11),
        syncedAt: DateTime.utc(2026, 12, 1, 11, 5),
      ),
    ]);

    final result = await jobs.upsertAll(subject.id!, <PrintJob>[
      PrintJob(
        printerId: subject.id!,
        jobId: '000001',
        filename: 'benchy.gcode',
        status: 'completed',
        startedAt: DateTime.utc(2026, 12, 21, 10),
        endedAt: DateTime.utc(2026, 12, 21, 11),
        syncedAt: DateTime.utc(2026, 12, 21, 11, 5),
      ),
    ]);

    expect(result.newJobs, 1);
    expect(result.archivedJobs, 1);
    final stored = await jobs.forPrinter(subject.id!);
    expect(stored, hasLength(2));
    expect(stored.map((job) => job.jobId).toSet(), hasLength(2));
    expect(stored.firstWhere((job) => job.jobId == '000001').startedAt,
        DateTime.utc(2026, 12, 21, 10));
  });
}
