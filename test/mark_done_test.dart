import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printer_maintenance/data/database.dart';
import 'package:printer_maintenance/data/models.dart';
import 'package:printer_maintenance/data/repositories.dart';
import 'package:printer_maintenance/main.dart';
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
    tempDir = await Directory.systemTemp.createTemp('mark_done_test');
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

  Future<void> settle(WidgetTester tester, {int frames = 16}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<int> seedPrinter(WidgetTester tester, List<String> taskNames) async {
    tester.view.physicalSize = const Size(430, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final printers = PrinterRepository();
    final printerId = await printers.insert(
      Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
    );
    final tasks = TaskRepository();
    final defs = await tasks.definitions();
    for (final name in taskNames) {
      await tasks.assign(
        printerId: printerId,
        taskId: defs.firstWhere((d) => d.name == name).id!,
        intervalHours: 100,
      );
    }

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('Voron'));
    await tester.tap(find.text('Voron').first);
    await pumpUntil(tester, find.text('Never done'));
    await settle(tester);
    return printerId;
  }

  testWidgets('Mark done now resets the timer and dates the job', (tester) async {
    final printerId = await seedPrinter(tester, <String>['Belts']);

    final cardMenu = find.descendant(
      of: find.ancestor(of: find.text('Belts'), matching: find.byType(Card)),
      matching: find.byType(PopupMenuButton<String>),
    );
    await tester.tap(cardMenu);
    await settle(tester);
    await tester.tap(find.text('Mark done now'));
    await settle(tester);

    final stored = (await TaskRepository().schedulesFor(printerId)).single;
    expect(stored.lastDoneAt, isNotNull);
    expect(
      TaskRepository().schedulesFor(printerId),
      completion(hasLength(1)),
    );
    final entries = await LogRepository().forPrinter(printerId);
    expect(entries, hasLength(1));
    expect(entries.single.title, 'Belts');

    expect(find.text('Never done'), findsNothing);
    expect(find.textContaining('Last done'), findsOneWidget);
    expect(find.byType(PrinterDetailScreen), findsOneWidget);
  });

  testWidgets('selection mode marks the ticked tasks done together',
      (tester) async {
    final printerId = await seedPrinter(tester, <String>['Belts', 'Cutter', 'Fans']);

    await tester.tap(find.text('Select'));
    await settle(tester);
    expect(find.text('Select tasks'), findsOneWidget);

    // Ticking is additive; Select all and Clear flip the whole list.
    await tester.tap(find.text('Belts'));
    await tester.tap(find.text('Cutter'));
    await settle(tester);
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Select all'));
    await settle(tester);
    expect(find.text('3 selected'), findsOneWidget);
    await tester.tap(find.text('Clear'));
    await settle(tester);
    expect(find.text('Select tasks'), findsOneWidget);

    await tester.tap(find.text('Belts'));
    await tester.tap(find.text('Cutter'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Mark done'));
    await settle(tester);

    final schedules = await TaskRepository().schedulesFor(printerId);
    final byName = {for (final s in schedules) s.taskName: s};
    expect(byName['Belts']!.lastDoneAt, isNotNull);
    expect(byName['Cutter']!.lastDoneAt, isNotNull);
    expect(byName['Fans']!.lastDoneAt, isNull);

    final entries = await LogRepository().forPrinter(printerId);
    expect(entries.map((e) => e.title).toSet(), <String>{'Belts', 'Cutter'});

    // Selection mode is over and the two done cards have gone green.
    expect(find.text('Select tasks'), findsNothing);
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Never done'), findsOneWidget); // only Fans
  });
}
