import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printer_maintenance/data/database.dart';
import 'package:printer_maintenance/data/repositories.dart';
import 'package:printer_maintenance/main.dart';
import 'package:printer_maintenance/ui/screens/edit_printer_screen.dart';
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

/// Drives the app the way a Mac user does: a real press on the sidebar, a
/// sheet opened from the menu, a part added and used. Runs headless at a size
/// the test chooses, so it does not care what display the machine has, and it
/// cannot be derailed by a window that moved or a screen that resized.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('macos_flow_test');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await AppDatabase.resetForTesting();
    AppDatabase.factoryOverride = databaseFactoryFfiNoIsolate;
    AppDatabase.pathOverride = inMemoryDatabasePath;
  });

  tearDown(() async {
    await AppDatabase.resetForTesting();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  /// The macOS look comes from the platform, so overriding it exercises the
  /// desktop shell from a headless test. It must be undone inside the body.
  Future<void> onMac(Future<void> Function() body) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 50));
      if (finder.evaluate().isNotEmpty) return;
    }
    throw TestFailure('Timed out waiting for: $finder');
  }

  Future<void> settle(WidgetTester tester, {int frames = 24}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> addPrinter(WidgetTester tester, String name) async {
    await tester.tap(
      find.widgetWithText(FilledButton, 'Add printer').first,
    );
    await pumpUntil(tester, find.byType(EditPrinterScreen));
    await settle(tester);

    await tester.enterText(
      find
          .descendant(
            of: find.byType(EditPrinterScreen),
            matching: find.byType(TextFormField),
          )
          .first,
      name,
    );
    await settle(tester);

    final scrollable = find
        .descendant(
          of: find.byType(EditPrinterScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    final save = find.descendant(
      of: find.byType(EditPrinterScreen),
      matching: find.byType(FilledButton),
    );
    await tester.scrollUntilVisible(save, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(save);
    await pumpUntil(tester, find.text('Spare Parts'));
    await settle(tester);
  }

  testWidgets('the spare-parts sheet opens, saves, uses stock and closes',
      (tester) async {
    await onMac(() async {
      tester.view.physicalSize = const Size(1180, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const PrinterMaintenanceApp());
      await pumpUntil(tester, find.text('No printers yet'));
      await addPrinter(tester, 'Voron');

      // A real press on the sidebar tile, not a synthetic screen coordinate.
      await tester.tap(find.text('Spare Parts'));
      await pumpUntil(tester, find.byType(PartsScreen));
      await settle(tester);

      expect(find.text('Done'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);

      // The Mac puts "add" in the title bar.
      await tester.tap(find.byTooltip('Add part'));
      await pumpUntil(tester, find.text('Add part').last);
      await settle(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Test nozzle',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'In stock'),
        '3',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Reorder at'),
        '2',
      );
      await settle(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await pumpUntil(tester, find.text('Test nozzle'));
      await settle(tester);

      final stored = (await PartRepository().all()).single;
      expect(stored.quantity, 3);

      // Use one from the row's menu.
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('Test nozzle'),
            matching: find.byType(Card),
          ),
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Use one'));
      await settle(tester);

      expect((await PartRepository().all()).single.quantity, 2);

      // Done closes the sheet, and the dashboard now flags the low stock.
      await tester.tap(find.text('Done'));
      await pumpUntil(tester, find.text('1 spare part needs reordering'));
    });
  });

  testWidgets('the log form takes a part off the shelf on macOS',
      (tester) async {
    await onMac(() async {
      tester.view.physicalSize = const Size(1180, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const PrinterMaintenanceApp());
      await pumpUntil(tester, find.text('No printers yet'));
      await addPrinter(tester, 'Voron');

      await tester.tap(find.text('Spare Parts'));
      await pumpUntil(tester, find.byType(PartsScreen));
      await settle(tester);
      await tester.tap(find.byTooltip('Add part'));
      await pumpUntil(tester, find.text('Add part').last);
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Brass nozzle',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'In stock'),
        '5',
      );
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await pumpUntil(tester, find.text('Brass nozzle'));
      await settle(tester);
      await tester.tap(find.text('Done'));
      await pumpUntil(tester, find.text('Spare Parts'));
      await settle(tester);

      // A maintenance job that consumes one.
      await tester.tap(find.text('Voron').first);
      await pumpUntil(tester, find.text('New Log Entry'));
      await settle(tester);
      await tester.tap(find.text('New Log Entry'));
      await pumpUntil(tester, find.text('Log maintenance'));
      await settle(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'What did you do?'),
        'Swapped nozzle',
      );
      await settle(tester);

      await tester.tap(find.text('Nothing from stock'));
      await settle(tester);
      await tester.tap(find.textContaining('Brass nozzle').last);
      await settle(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'How many'),
        '2',
      );
      await settle(tester);

      await tester.tap(find.widgetWithText(FilledButton, 'Save Entry'));
      await pumpUntil(tester, find.text('Schedule'));
      await settle(tester);

      expect((await PartRepository().all()).single.quantity, 3);
      final entry = (await LogRepository().recent(limit: 1)).single;
      expect(entry.partQuantity, 2);
    });
  });
}
