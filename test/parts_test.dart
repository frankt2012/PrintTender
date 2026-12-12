import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printer_maintenance/data/database.dart';
import 'package:printer_maintenance/data/models.dart';
import 'package:printer_maintenance/data/repositories.dart';
import 'package:printer_maintenance/services/backup.dart';
import 'package:printer_maintenance/services/csv_export.dart';
import 'package:printer_maintenance/ui/screens/parts_screen.dart';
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
  late PartRepository parts;
  late PrinterRepository printers;
  late LogRepository logs;
  final backup = BackupService();

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('printer_parts_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    parts = PartRepository();
    printers = PrinterRepository();
    logs = LogRepository();
    // In-memory is the only factory that resolves under the fake clock the
    // widget test below runs on.
    AppDatabase.factoryOverride = databaseFactoryFfiNoIsolate;
    AppDatabase.pathOverride = inMemoryDatabasePath;
    await AppDatabase.instance.database;
  });

  tearDownAll(() async {
    await AppDatabase.resetForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  setUp(() async {
    for (final part in await parts.all()) {
      await parts.delete(part.id!);
    }
    for (final printer in await printers.all(includeArchived: true)) {
      await printers.delete(printer.id!);
    }
  });

  Part part({
    String name = 'Brass nozzle 0.4',
    int quantity = 3,
    int reorderLevel = 1,
    String? category,
    String? location,
    double? unitCost,
  }) {
    final now = DateTime(2026, 12, 11, 10);
    return Part(
      name: name,
      category: category,
      quantity: quantity,
      reorderLevel: reorderLevel,
      unitCost: unitCost,
      location: location,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('Part', () {
    test('is low stock at or below the reorder level', () {
      expect(part(quantity: 3, reorderLevel: 1).isLowStock, isFalse);
      expect(part(quantity: 1, reorderLevel: 1).isLowStock, isTrue);
      expect(part(quantity: 0, reorderLevel: 1).isLowStock, isTrue);
    });

    test('labels what is on the shelf', () {
      expect(part(quantity: 3).stockLabel, '3 left');
      expect(part(quantity: 0).stockLabel, 'Out of stock');
    });

    test('never stores a negative count', () {
      final map = part(quantity: -2, reorderLevel: -1).toMap();
      expect(map['quantity'], 0);
      expect(map['reorder_level'], 0);
    });
  });

  group('PartRepository', () {
    test('round-trips a part', () async {
      final id = await parts.insert(part(
        category: 'Nozzles',
        location: 'Shelf B2',
        unitCost: 12.5,
      ));

      final stored = (await parts.byId(id))!;
      expect(stored.name, 'Brass nozzle 0.4');
      expect(stored.category, 'Nozzles');
      expect(stored.location, 'Shelf B2');
      expect(stored.unitCost, 12.5);
      expect(stored.quantity, 3);
    });

    test('lists only what is at or below its reorder level', () async {
      await parts.insert(part(name: 'Full', quantity: 5, reorderLevel: 1));
      await parts.insert(part(name: 'Low', quantity: 1, reorderLevel: 1));
      await parts.insert(part(name: 'Out', quantity: 0, reorderLevel: 2));

      final low = await parts.lowStock();
      expect(
        low.map((p) => p.name),
        containsAll(<String>['Low', 'Out']),
      );
      expect(low.map((p) => p.name), isNot(contains('Full')));
    });

    test('consuming stops at zero', () async {
      final id = await parts.insert(part(quantity: 2));
      await parts.consume(id, 1);
      expect((await parts.byId(id))!.quantity, 1);
      await parts.consume(id, 5);
      expect((await parts.byId(id))!.quantity, 0);
    });

    test('restocking adds to what is there', () async {
      final id = await parts.insert(part(quantity: 1));
      await parts.restock(id, 4);
      expect((await parts.byId(id))!.quantity, 5);
    });

    test('deleting a part keeps the history that used it', () async {
      final printerId = await printers.insert(
        Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
      );
      final partId = await parts.insert(part());
      await logs.insert(LogEntry(
        printerId: printerId,
        partId: partId,
        partQuantity: 1,
        title: 'Replaced nozzle',
        performedAt: DateTime(2026, 12, 11),
        createdAt: DateTime(2026, 12, 11),
      ));

      await parts.delete(partId);

      final entries = await logs.forPrinter(printerId);
      expect(entries, hasLength(1));
      expect(entries.single.partId, isNull);
      expect(entries.single.title, 'Replaced nozzle');
    });
  });

  group('logging a part', () {
    test('the history joins the part name and quantity', () async {
      final printerId = await printers.insert(
        Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
      );
      final partId = await parts.insert(part(name: 'PTFE tube'));

      await logs.insert(LogEntry(
        printerId: printerId,
        partId: partId,
        partQuantity: 2,
        title: 'New PTFE',
        performedAt: DateTime(2026, 12, 11, 9),
        createdAt: DateTime(2026, 12, 11, 9),
      ));

      final entry = (await logs.forPrinter(printerId)).single;
      expect(entry.partName, 'PTFE tube');
      expect(entry.partQuantity, 2);
    });
  });

  group('CSV', () {
    test('history escapes quotes, commas and newlines', () async {
      final printerId = await printers.insert(
        Printer(name: 'Voron, 350', createdAt: DateTime(2026, 1, 1)),
      );
      final partId = await parts.insert(part(name: 'Nozzle "CHT"'));
      await logs.insert(LogEntry(
        printerId: printerId,
        partId: partId,
        partQuantity: 1,
        title: 'Swapped',
        performedAt: DateTime(2026, 12, 11),
        hoursAtService: 12.5,
        cost: 9.5,
        notes: 'Line one\nline two',
        createdAt: DateTime(2026, 12, 11),
      ));

      final csv = CsvExport.history(
        await logs.all(),
        <int, String>{printerId: 'Voron, 350'},
      );

      final lines = csv.split('\r\n');
      expect(lines.first, startsWith('Date,Printer,Task'));
      expect(csv, contains('"Voron, 350"'));
      expect(csv, contains('"Nozzle ""CHT"""'));
      expect(csv, contains('"Line one\nline two"'));
      expect(csv, contains('2026-12-11'));
      expect(csv.endsWith('\r\n'), isTrue);
    });

    test('inventory lists the shelf with its reorder level', () async {
      await parts.insert(part(
        name: 'Silicone sock',
        quantity: 2,
        reorderLevel: 4,
        category: 'Hotend',
      ));

      final csv = CsvExport.inventory(await parts.all());
      final lines = csv.trim().split('\r\n');

      expect(lines.first, startsWith('Name,Category,Quantity'));
      expect(lines[1], startsWith('Silicone sock,Hotend,2,4'));
    });
  });

  group('backup', () {
    test('parts and their log links survive a round trip', () async {
      final printerId = await printers.insert(
        Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
      );
      final partId = await parts.insert(part(name: 'Thermistor', quantity: 4));
      await logs.insert(LogEntry(
        printerId: printerId,
        partId: partId,
        partQuantity: 1,
        title: 'Thermistor swap',
        performedAt: DateTime(2026, 12, 11),
        createdAt: DateTime(2026, 12, 11),
      ));

      final roundTripped = backup.decode(
        backup.encode(await backup.snapshot()),
      );
      await backup.restore(roundTripped);

      final restored = (await parts.all()).single;
      expect(restored.name, 'Thermistor');
      expect(restored.quantity, 4);

      final entry = (await logs.forPrinter(printerId)).single;
      expect(entry.partName, 'Thermistor');
      expect(entry.partQuantity, 1);
    });

    test('a format-3 backup restores without parts', () async {
      final printerId = await printers.insert(
        Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
      );
      await parts.insert(part(name: 'Later part'));

      final snapshot = await backup.snapshot();
      snapshot['format'] = 3;
      snapshot.remove('parts');

      await backup.restore(backup.decode(backup.encode(snapshot)));

      expect(await parts.all(), isEmpty);
      expect((await printers.byId(printerId))!.name, 'Voron');
    });
  });

  testWidgets('the macOS sheet always has a way out', (tester) async {
    // pushPage makes every screen a modal sheet on the Mac, with no back
    // button; a screen that forgets its own dismissal traps the user.
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await tester.pumpWidget(const MaterialApp(home: PartsScreen()));
    await tester.pump();

    expect(find.text('Done'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byTooltip('Add part'), findsOneWidget);
  });
}
