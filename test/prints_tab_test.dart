import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printer_maintenance/data/database.dart';
import 'package:printer_maintenance/data/models.dart';
import 'package:printer_maintenance/data/repositories.dart';
import 'package:printer_maintenance/ui/screens/printer_detail_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate, inMemoryDatabasePath;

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

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('prints_tab_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await AppDatabase.resetForTesting();
    AppDatabase.factoryOverride = databaseFactoryFfiNoIsolate;
    AppDatabase.pathOverride = inMemoryDatabasePath;
  });

  tearDown(() async {
    await AppDatabase.resetForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('timed out waiting for $finder');
  }

  Future<int> seed({String? url}) async {
    final printerId = await PrinterRepository().insert(Printer(
      name: 'K2 Plus',
      totalPrintHours: 42,
      moonrakerUrl: url,
      createdAt: DateTime(2026, 1, 1),
    ));
    return printerId;
  }

  Future<void> openPrintsTab(WidgetTester tester, int printerId) async {
    tester.view.physicalSize = const Size(430, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: PrinterDetailScreen(printerId: printerId),
    ));
    await pumpUntil(tester, find.text('Prints'));

    await tester.tap(find.text('Prints'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('an unconnected printer offers Moonraker', (tester) async {
    final printerId = await seed();
    await openPrintsTab(tester, printerId);

    expect(find.text('Connect to Moonraker'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Connect'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
  });

  testWidgets('a connected printer lists what it printed', (tester) async {
    final printerId = await seed(url: 'http://192.168.1.243:7125');
    await PrintJobRepository().upsertAll(printerId, <PrintJob>[
      PrintJob(
        printerId: printerId,
        jobId: '000001',
        filename: '.Lowes+Tote_gcode.3mf/Lowes+Tote_gcode_plate_2.gcode',
        status: 'completed',
        endedAt: DateTime(2026, 11, 14, 18, 26),
        printDuration: 17828.8,
        filamentUsed: 59493.2,
        syncedAt: DateTime(2026, 11, 16, 12),
      ),
    ]);

    await openPrintsTab(tester, printerId);

    expect(find.text('192.168.1.243'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Lowes+Tote_gcode_plate_2.gcode'), findsOneWidget);
    expect(find.textContaining('4 h 57 m'), findsOneWidget);
    expect(find.textContaining('59 m'), findsOneWidget);
  });
}
