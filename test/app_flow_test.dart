import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:printer_maintenance/data/database.dart';
import 'package:printer_maintenance/data/models.dart';
import 'package:printer_maintenance/data/repositories.dart';
import 'package:printer_maintenance/main.dart';
import 'package:printer_maintenance/services/device_settings.dart';
import 'package:printer_maintenance/ui/screens/add_log_entry_screen.dart';
import 'package:printer_maintenance/ui/screens/edit_printer_screen.dart';
import 'package:printer_maintenance/ui/screens/parts_screen.dart';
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

/// Pumps until [finder] matches, so we never wait on the perpetual spinner
/// animation shown while the database is opening.
Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for: $finder');
}

/// Pumps until [finder] matches nothing — used to wait out route transitions so
/// that widgets on the outgoing screen cannot be matched by mistake.
Future<void> pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isEmpty) return;
  }
  throw TestFailure(
    'Timed out waiting for disappearance of: $finder',
  );
}

/// Runs animations (bottom sheets, dialogs, route transitions) to completion.
Future<void> settle(WidgetTester tester, {int frames = 24}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Waits for [finder], lets animations finish, then taps.
Future<void> tapWhenReady(WidgetTester tester, Finder finder) async {
  await pumpUntil(tester, finder);
  await settle(tester);
  await tester.tap(finder);
}

Finder buttonIn(Type screen, Type button) => find.descendant(
      of: find.byType(screen),
      matching: find.byType(button),
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('printer_maintenance_ui');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    await AppDatabase.resetForTesting();
    // In-memory SQLite is the only flavour that resolves under the fake async
    // clock that widget tests run on.
    AppDatabase.factoryOverride = databaseFactoryFfiNoIsolate;
    AppDatabase.pathOverride = inMemoryDatabasePath;
  });

  tearDown(() async {
    await AppDatabase.resetForTesting();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  void configurePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(411, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// A 1280x800 dp window: over the 600 dp breakpoint, so the tablet shell is
  /// the automatic choice.
  void configureTablet(WidgetTester tester) {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// Fills in and submits the printer form. `seedEssentials` mirrors the
  /// \"Start with the eight essentials\" checkbox, which is on by default.
  Future<void> addPrinter(
    WidgetTester tester,
    String name, {
    bool seedEssentials = false,
    bool tabletShell = false,
  }) async {
    await tapWhenReady(
      tester,
      find.widgetWithText(FloatingActionButton, 'Add printer'),
    );
    await pumpUntil(tester, find.byType(EditPrinterScreen));
    await settle(tester);

    await tester.enterText(
      find.descendant(
        of: find.byType(EditPrinterScreen),
        matching: find.byType(TextFormField),
      ).first,
      name,
    );
    await settle(tester);

    // The form grew past the fold, and the button list is built lazily, so the
    // save button has to be scrolled into existence before it can be tapped.
    final scrollable = find
        .descendant(
          of: find.byType(EditPrinterScreen),
          matching: find.byType(Scrollable),
        )
        .first;

    if (!seedEssentials) {
      final toggle = find.text('Start with the eight essentials');
      await tester.scrollUntilVisible(toggle, 240, scrollable: scrollable);
      await settle(tester);
      await tester.tap(toggle);
      await settle(tester);
    }

    final save = buttonIn(EditPrinterScreen, FilledButton);
    await tester.scrollUntilVisible(save, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(save);

    await pumpUntilGone(tester, find.byType(EditPrinterScreen));
    // The phone overview lists printers under MY PRINTERS; the tablet shell
    // keeps them in the sidebar, so it has nothing extra to wait for here.
    if (!tabletShell) {
      await pumpUntil(tester, find.text('MY PRINTERS'));
    }
    await settle(tester);
  }

  Future<void> assignTask(WidgetTester tester, String taskName) async {
    await tapWhenReady(tester, find.text('Assign a maintenance task'));

    // The picker lists the whole library grouped by category, so a task that
    // sits late in the list has to be scrolled into existence first.
    await pumpUntil(tester, find.byType(BottomSheet));
    await settle(tester);
    if (find.text(taskName).evaluate().isEmpty) {
      final sheetList = find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text(taskName),
        200,
        scrollable: sheetList,
      );
    }

    await pumpUntil(tester, find.text(taskName));
    await settle(tester);
    await tester.tap(find.text(taskName).last);

    await pumpUntil(tester, find.byType(AlertDialog));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );

    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntil(tester, find.text('Never done'));
    await settle(tester);
  }

  /// Bumps the odometer via the dashboard's per-printer action.
  Future<void> setPrinterHours(WidgetTester tester, String value) async {
    await tapWhenReady(
      tester,
      find.widgetWithIcon(IconButton, Icons.speed_outlined),
    );
    await pumpUntil(tester, find.byType(AlertDialog));
    await settle(tester);

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      value,
    );
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );

    await pumpUntilGone(tester, find.byType(AlertDialog));
    await settle(tester);
  }

  Finder hoursFieldIn(Type screen) => find.descendant(
        of: find.byType(screen),
        matching: find.widgetWithText(TextFormField, 'Print hours at service'),
      );

  Future<void> saveLogEntry(WidgetTester tester) async {
    final save = buttonIn(AddLogEntryScreen, FilledButton);
    await tester.ensureVisible(save);
    await settle(tester);
    await tester.tap(save);
    await pumpUntilGone(tester, find.byType(AddLogEntryScreen));
    await pumpUntil(tester, find.text('MY PRINTERS'));
    await settle(tester);
  }

  /// Puts the dashboard in front of a printer that needs attention, with the
  /// given task assigned.
  Future<void> setUpDueTask(
    WidgetTester tester, {
    required String printerName,
    required String taskName,
    String? printHours,
  }) async {
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await addPrinter(tester, printerName);
    if (printHours != null) {
      await setPrinterHours(tester, printHours);
    }

    await tapWhenReady(tester, find.text(printerName));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);
    await assignTask(tester, taskName);

    await tester.pageBack();
    await pumpUntilGone(tester, find.byType(PrinterDetailScreen));
    await pumpUntil(tester, find.text('NEEDS ATTENTION'));
    await settle(tester);
  }

  testWidgets('a fresh install shows the empty state', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());

    await pumpUntil(tester, find.text('No printers yet'));
    expect(find.text('Add printer'), findsWidgets);
  });

  testWidgets('add a printer, assign a task, and see it flagged as due',
      (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await addPrinter(tester, 'Voron 2.4');
    expect(find.text('Voron 2.4'), findsOneWidget);

    // A brand-new printer with the seeding box unticked really has nothing on
    // its board.
    await tapWhenReady(tester, find.text('Voron 2.4'));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);

    await assignTask(tester, 'Build plate');

    // The task is scheduled and flagged as never performed.
    expect(find.text('Build plate'), findsOneWidget);
    expect(find.text('Never done'), findsOneWidget);
  });

  testWidgets('a new printer can start with the eight essentials',
      (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await addPrinter(tester, 'Bambu A1', seedEssentials: true);

    // Eight jobs exist and none of them are due, so the tile reads "All good"
    // rather than "No schedule", and nothing lands in Needs attention.
    await pumpUntil(tester, find.text('All good'));
    expect(find.text('No schedule'), findsNothing);
    expect(find.text('NEEDS ATTENTION'), findsNothing);
  });

  testWidgets('a printer remembers its nozzle and build-plate setup',
      (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await tapWhenReady(
      tester,
      find.widgetWithText(FloatingActionButton, 'Add printer'),
    );
    await pumpUntil(tester, find.byType(EditPrinterScreen));
    await settle(tester);

    await tester.enterText(
      find.descendant(
        of: find.byType(EditPrinterScreen),
        matching: find.byType(TextFormField),
      ).first,
      'Setup test',
    );
    await settle(tester);

    final scrollable = find
        .descendant(
          of: find.byType(EditPrinterScreen),
          matching: find.byType(Scrollable),
        )
        .first;

    // Nozzle type comes from the preset list...
    final nozzleType = find
        .widgetWithText(DropdownButtonFormField<String>, 'Not set')
        .first;
    await tester.scrollUntilVisible(nozzleType, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(nozzleType);
    await settle(tester);
    await tester.tap(find.text('Brass').last);
    await settle(tester);

    // ...the size is typed...
    final nozzleSize = find.widgetWithText(TextFormField, 'Size');
    await tester.scrollUntilVisible(nozzleSize, 240, scrollable: scrollable);
    await settle(tester);
    await tester.enterText(nozzleSize, '0.4 mm');
    await settle(tester);

    // ...and the build plate is picked. With the nozzle chosen, the only
    // dropdown still reading "Not set" is the plate.
    final plate = find
        .widgetWithText(DropdownButtonFormField<String>, 'Not set')
        .first;
    await tester.scrollUntilVisible(plate, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(plate);
    await settle(tester);
    await tester.tap(find.text('Textured PEI').last);
    await settle(tester);

    // Leave the essentials unchecked; this test is about the setup fields.
    final toggle = find.text('Start with the eight essentials');
    await tester.scrollUntilVisible(toggle, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(toggle);
    await settle(tester);

    final save = buttonIn(EditPrinterScreen, FilledButton);
    await tester.scrollUntilVisible(save, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(save);
    await pumpUntilGone(tester, find.byType(EditPrinterScreen));
    await pumpUntil(tester, find.text('MY PRINTERS'));
    await settle(tester);

    // The detail header shows the setup back.
    await tapWhenReady(tester, find.text('Setup test'));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);

    expect(find.text('0.4 mm Brass'), findsOneWidget);
    expect(find.text('Textured PEI'), findsOneWidget);
  });

  testWidgets('the export menu writes a real backup file', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await tapWhenReady(tester, find.byTooltip('More'));
    await pumpUntil(tester, find.text('Export backup'));
    expect(find.text('Import backup'), findsOneWidget);
    await settle(tester);

    // The export item is targeted by name, not position: the menu also holds
    // Settings and future entries.
    await tester.tap(find.text('Export backup'));

    // The export serialises the database and writes it to a real file, so it
    // finishes on the platform event loop rather than the fake test clock.
    // Give it both kinds of time until the document has actually landed.
    final files = <File>[];
    for (var attempt = 0; attempt < 100 && files.isEmpty; attempt++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      final written = tempDir
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.json'))
          .where((file) => file.lengthSync() > 0)
          .toList();
      files
        ..clear()
        ..addAll(written);
    }

    // Export hands the share sheet exactly one document. The sheet itself needs
    // a real platform, but the document it would share is checkable right here.
    expect(files, hasLength(1));
    final payload =
        jsonDecode(files.single.readAsStringSync()) as Map<String, Object?>;
    expect(payload['app'], 'printer_maintenance');
    expect(
      payload.keys,
      containsAll(<String>[
        'tasks',
        'printers',
        'printer_tasks',
        'log_entries',
      ]),
    );
    expect(
      files.single.uri.pathSegments.last,
      matches(RegExp(r'^printer-maintenance-\d{4}-\d{2}-\d{2}\.json$')),
    );
  });

  testWidgets('the settings screen shows and keeps the digest time',
      (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await tapWhenReady(tester, find.byTooltip('More'));
    await tapWhenReady(tester, find.text('Settings'));
    await pumpUntil(tester, find.text('Morning digest'));

    // Unset means 09:00, which the phone layout spells out in 12-hour form.
    expect(find.text('9:00 AM'), findsOneWidget);

    // Stored the way the picker stores it. Real file IO only lands while the
    // binding is running the real event loop, hence runAsync.
    await tester.runAsync(
      () => DeviceSettings.writeDigestMinutes(8 * 60 + 30),
    );
    await tester.pageBack();
    await settle(tester);

    await tapWhenReady(tester, find.byTooltip('More'));
    await tapWhenReady(tester, find.text('Settings'));
    await pumpUntil(tester, find.text('Morning digest'));

    // The pane paints the default first and swaps in the stored value when the
    // read returns, so wait for the swap rather than the first frame.
    for (var attempt = 0; attempt < 50; attempt++) {
      if (find.text('8:30 AM').evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    expect(find.text('8:30 AM'), findsOneWidget);
  });

  testWidgets('a wide screen gets the tablet shell, and a printer opens '
      'beside the list', (tester) async {
    configureTablet(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    // Automatic layout, and 800 dp on the short side is over the breakpoint.
    expect(find.text('All printers'), findsOneWidget);

    await addPrinter(tester, 'Voron 2.4', tabletShell: true);
    await pumpUntil(tester, find.text('Voron 2.4'));

    await tester.tap(find.text('Voron 2.4').first);
    await pumpUntil(tester, find.byType(PrinterDetailScreen));
    await settle(tester);

    // Opened in the content well, not pushed over it.
    final detail = tester.widget<PrinterDetailScreen>(
      find.byType(PrinterDetailScreen),
    );
    expect(detail.embedded, isTrue);
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('All printers'), findsOneWidget);
  });

  testWidgets('the layout preference can force the phone shell on a wide '
      'screen', (tester) async {
    configureTablet(tester);
    // Real file IO only lands while the binding runs the real event loop.
    await tester.runAsync(
      () => DeviceSettings.writeTabletLayout(TabletLayoutMode.never),
    );

    await tester.pumpWidget(const PrinterMaintenanceApp());

    // The preference arrives after the first frame, so wait for the sidebar to
    // disappear rather than asserting on the first paint.
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline) &&
        find.text('All printers').evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }

    expect(find.text('All printers'), findsNothing);
    expect(find.text('No printers yet'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testWidgets('a task can be created from the assign sheet', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await addPrinter(tester, 'Prusa MK4');
    await tapWhenReady(tester, find.text('Prusa MK4'));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);

    await tapWhenReady(tester, find.text('Assign a maintenance task'));
    await pumpUntil(tester, find.byType(BottomSheet));
    await settle(tester);

    await tester.tap(find.text('New maintenance task'));
    await pumpUntil(tester, find.byType(AlertDialog));
    await settle(tester);

    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextFormField),
          )
          .first,
      'Clean the filament path',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await settle(tester);

    // Creating it returns to the assign flow with the new task selected, so
    // the schedule dialog is already asking about it.
    await pumpUntil(tester, find.text('Schedule "Clean the filament path"'));
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('a calendar-only task hides the print-hours field and still resets',
      (tester) async {
    configurePhone(tester);
    // "Belts" is scheduled every 6 months and has no hour interval.
    await setUpDueTask(
      tester,
      printerName: 'Prusa MK4',
      taskName: 'Belts',
    );

    await tapWhenReady(tester, find.widgetWithText(TextButton, 'Log'));
    await pumpUntil(tester, find.byType(AddLogEntryScreen));
    await settle(tester);

    // The reading is meaningless for a calendar-only task, so it is not asked
    // for...
    expect(hoursFieldIn(AddLogEntryScreen), findsNothing);
    expect(
      find.text(
        'This task is scheduled by calendar only, so print hours are not '
        'needed.',
      ),
      findsOneWidget,
    );

    await saveLogEntry(tester);

    // ...and logging without it still clears the reminder.
    await pumpUntil(tester, find.text('All good'));
    expect(find.text('NEEDS ATTENTION'), findsNothing);
    expect(find.text('Belts'), findsOneWidget); // recent activity
  });

  testWidgets('the printer odometer can be updated from the dashboard',
      (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));

    await addPrinter(tester, 'Voron 2.4');
    expect(find.textContaining('0 h'), findsOneWidget);

    await setPrinterHours(tester, '412');

    expect(find.textContaining('412 h'), findsOneWidget);
    expect(find.textContaining('0 h'), findsNothing);
  });

  testWidgets('an hour-scheduled task prefills the odometer and then resets',
      (tester) async {
    configurePhone(tester);
    // "Nozzle" is scheduled every 200 print hours (and every 3 months).
    await setUpDueTask(
      tester,
      printerName: 'Voron 2.4',
      taskName: 'Nozzle',
      printHours: '120',
    );

    await tapWhenReady(tester, find.widgetWithText(TextButton, 'Log'));
    await pumpUntil(tester, find.byType(AddLogEntryScreen));
    await settle(tester);

    // The field is offered, and it is already filled with the odometer, so the
    // common case is simply accepting it.
    final hoursField = hoursFieldIn(AddLogEntryScreen);
    expect(hoursField, findsOneWidget);
    final editable = tester.widget<EditableText>(
      find.descendant(of: hoursField, matching: find.byType(EditableText)),
    );
    expect(editable.controller.text, '120');

    await saveLogEntry(tester);

    await pumpUntil(tester, find.text('All good'));
    expect(find.text('NEEDS ATTENTION'), findsNothing);
  });

  testWidgets('logging a higher reading moves the odometer forward',
      (tester) async {
    configurePhone(tester);
    await setUpDueTask(
      tester,
      printerName: 'Voron 2.4',
      taskName: 'Nozzle',
      printHours: '120',
    );

    await tapWhenReady(tester, find.widgetWithText(TextButton, 'Log'));
    await pumpUntil(tester, find.byType(AddLogEntryScreen));
    await settle(tester);

    // Type the newer reading the machine reports; it should become the printer
    // total without any extra switch to flip.
    await tester.enterText(hoursFieldIn(AddLogEntryScreen), '260');
    await settle(tester);

    await saveLogEntry(tester);

    await pumpUntil(tester, find.textContaining('260 h'));
    expect(find.textContaining('120 h'), findsNothing);
  });

  testWidgets('logging a nozzle task moves the nozzle, not the machine',
      (tester) async {
    configurePhone(tester);

    // A two-toolhead machine whose second nozzle has done far less printing
    // than the chassis.
    final printers = PrinterRepository();
    final printerId = await printers.insert(Printer(
      name: 'Snapmaker U1',
      totalPrintHours: 300,
      createdAt: DateTime(2026, 1, 1),
    ));
    final printer = (await printers.byId(printerId))!;

    final nozzles = NozzleRepository();
    await nozzles.insert(
      Nozzle(printerId: printerId, position: 1, totalPrintHours: 300),
    );
    final nozzleId = await nozzles.insert(Nozzle(
      printerId: printerId,
      position: 2,
      label: 'Hardened 0.6',
      nozzleSize: '0.6 mm',
      totalPrintHours: 40,
    ));

    final definitions = await TaskRepository().definitions();
    final nozzleTask =
        definitions.firstWhere((d) => d.name == 'Nozzle');
    final tasks = TaskRepository();
    await tasks.assign(
      printerId: printerId,
      taskId: nozzleTask.id!,
      intervalHours: 200,
      nozzleId: nozzleId,
    );
    final schedule = (await tasks.schedulesFor(printerId)).single;

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<bool>(
                  builder: (_) => AddLogEntryScreen(
                    initialPrinter: printer,
                    initialSchedule: schedule,
                  ),
                ),
              ),
              child: const Text('Open log'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open log'));
    await pumpUntil(tester, find.byType(AddLogEntryScreen));
    await settle(tester);

    // The task's own nozzle supplies the reading, not the chassis.
    expect(
      find.widgetWithText(TextFormField, 'Nozzle hours at service'),
      findsOneWidget,
    );
    expect(
      find.text('Hardened 0.6 currently reads 40 h'),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nozzle hours at service'),
      '55',
    );
    await settle(tester);

    await tester.tap(buttonIn(AddLogEntryScreen, FilledButton));
    await pumpUntilGone(tester, find.byType(AddLogEntryScreen));

    final updated = await nozzles.forPrinter(printerId);
    expect(updated[1].totalPrintHours, 55);
    expect((await printers.byId(printerId))!.totalPrintHours, 300);
  });

  testWidgets('a second nozzle survives the printer form', (tester) async {
    configurePhone(tester);
    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('No printers yet'));
    await addPrinter(tester, 'Two heads');

    await tapWhenReady(tester, find.text('Two heads'));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);

    // The printer's own menu, not the schedule card's.
    await tapWhenReady(tester, find.byType(PopupMenuButton<String>).first);
    await settle(tester);
    await tapWhenReady(tester, find.text('Edit printer').last);
    await pumpUntil(tester, find.byType(EditPrinterScreen));
    await settle(tester);

    final scrollable = find
        .descendant(
          of: find.byType(EditPrinterScreen),
          matching: find.byType(Scrollable),
        )
        .first;

    final addNozzle = find.widgetWithText(TextButton, 'Add nozzle');
    await tester.scrollUntilVisible(addNozzle, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(addNozzle);
    await settle(tester);

    final labels = find.descendant(
      of: find.byType(EditPrinterScreen),
      matching: find.widgetWithText(TextFormField, 'Label (optional)'),
    );
    expect(labels, findsNWidgets(2));
    await tester.enterText(labels.last, 'Hardened 0.6');
    await settle(tester);

    final save = buttonIn(EditPrinterScreen, FilledButton);
    await tester.scrollUntilVisible(save, 240, scrollable: scrollable);
    await settle(tester);
    await tester.tap(save);
    await pumpUntilGone(tester, find.byType(EditPrinterScreen));
    await settle(tester);

    final printer = (await PrinterRepository().all()).single;
    final nozzles = await NozzleRepository().forPrinter(printer.id!);
    expect(nozzles, hasLength(2));
    expect(nozzles.last.label, 'Hardened 0.6');
    expect(find.textContaining('Nozzles'), findsOneWidget);
  });

  testWidgets('a task can be tied to a nozzle', (tester) async {
    configurePhone(tester);

    final printers = PrinterRepository();
    final printerId = await printers.insert(
      Printer(name: 'Trident', createdAt: DateTime(2026, 1, 1)),
    );
    final nozzles = NozzleRepository();
    await nozzles.insert(
      Nozzle(printerId: printerId, position: 1, totalPrintHours: 0),
    );
    await nozzles.insert(Nozzle(
      printerId: printerId,
      position: 2,
      label: 'Hardened 0.6',
      totalPrintHours: 0,
    ));

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('Trident'));
    await tapWhenReady(tester, find.text('Trident'));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);

    await tapWhenReady(tester, find.text('Assign a maintenance task'));
    await pumpUntil(tester, find.byType(BottomSheet));
    await settle(tester);
    await tester.tap(find.text('Belts').last);
    await pumpUntil(tester, find.byType(AlertDialog));
    await settle(tester);

    // More than one nozzle means the dialog asks which one wears the job.
    expect(find.text('Applies to'), findsOneWidget);
    await tester.tap(find.text('Whole printer'));
    await settle(tester);
    await tester.tap(find.text('Hardened 0.6').last);
    await settle(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntil(tester, find.text('Never done'));
    await settle(tester);

    // The card names the toolhead under the task.
    expect(find.text('Hardened 0.6'), findsOneWidget);

    final schedule = (await TaskRepository().schedulesFor(printerId)).single;
    final stored = await nozzles.forPrinter(printerId);
    expect(schedule.nozzleId, stored.last.id);
  });

  testWidgets('snoozing hides a task and clearing brings it back',
      (tester) async {
    configurePhone(tester);

    // 200 h on the clock, so a 100 h belt interval is well overdue while a
    // 1000 h fan interval is barely touched: the two tasks have a real order.
    final printers = PrinterRepository();
    final printerId = await printers.insert(
      Printer(
        name: 'Voron',
        totalPrintHours: 200,
        createdAt: DateTime(2026, 1, 1),
      ),
    );
    final tasks = TaskRepository();
    final definitions = await tasks.definitions();
    final belts = await tasks.assign(
      printerId: printerId,
      taskId: definitions.firstWhere((d) => d.name == 'Belts').id!,
      intervalHours: 100,
    );
    final fans = await tasks.assign(
      printerId: printerId,
      taskId: definitions.firstWhere((d) => d.name == 'Fans').id!,
      intervalHours: 1000,
    );
    for (final id in <int>[belts, fans]) {
      await tasks.markDone(
        printerTaskId: id,
        performedAt: DateTime(2026, 1, 1),
        hoursAtService: 0,
      );
    }

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('NEEDS ATTENTION'));
    await tapWhenReady(tester, find.text('Voron'));
    await pumpUntil(tester, find.text('Belts'));
    await settle(tester);
    expect(
      tester.getTopLeft(find.text('Belts')).dy <
          tester.getTopLeft(find.text('Fans')).dy,
      isTrue,
      reason: 'the overdue task should rank first to begin with',
    );

    // The menu inside Belts' own card; with two tasks there are two of them,
    // and the printer's menu lives in the app bar.
    final cardMenu = find.descendant(
      of: find.ancestor(
        of: find.text('Belts'),
        matching: find.byType(Card),
      ),
      matching: find.byType(PopupMenuButton<String>),
    );
    await tester.tap(cardMenu);
    await settle(tester);
    await tapWhenReady(tester, find.text('Snooze 1 day'));
    await pumpUntil(tester, find.textContaining('Snoozed until'));
    await settle(tester);

    // Snoozed, but still where its wear puts it: above the fresher task.
    expect(
      tester.getTopLeft(find.text('Belts')).dy <
          tester.getTopLeft(find.text('Fans')).dy,
      isTrue,
      reason: 'a snoozed task should keep its rank instead of sinking',
    );

    // The dashboard no longer reports it...
    await tester.pageBack();
    await pumpUntilGone(tester, find.byType(PrinterDetailScreen));
    await pumpUntil(tester, find.text('All good'));

    // ...and clearing the snooze brings it straight back.
    await tapWhenReady(tester, find.text('Voron'));
    await pumpUntil(tester, find.textContaining('Snoozed until'));
    await settle(tester);
    await tester.tap(cardMenu);
    await settle(tester);
    await tapWhenReady(tester, find.text('Clear snooze'));
    await pumpUntilGone(tester, find.textContaining('Snoozed until'));
    await settle(tester);

    // Back on the board, in its old place.
    expect(find.text('Snoozed'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Belts')).dy <
          tester.getTopLeft(find.text('Fans')).dy,
      isTrue,
    );
  });

  testWidgets('logging a job takes stock off the shelf', (tester) async {
    configurePhone(tester);

    final printers = PrinterRepository();
    final printerId = await printers.insert(
      Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
    );
    final parts = PartRepository();
    final partId = await parts.insert(Part(
      name: 'Brass nozzle 0.4',
      quantity: 3,
      reorderLevel: 1,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    ));

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('Voron'));
    await tapWhenReady(tester, find.text('Voron'));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);

    await tapWhenReady(
      tester,
      find.widgetWithText(FloatingActionButton, 'Log maintenance'),
    );
    await pumpUntil(tester, find.byType(AddLogEntryScreen));
    await settle(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'What did you do?'),
      'Swapped nozzle',
    );
    await settle(tester);

    // The shelf offers its parts; picking one asks how many.
    await tester.tap(find.text('Nothing from stock'));
    await settle(tester);
    await tester.tap(find.textContaining('Brass nozzle 0.4').last);
    await settle(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'How many'),
      '2',
    );
    await settle(tester);

    await tester.tap(buttonIn(AddLogEntryScreen, FilledButton));
    await pumpUntilGone(tester, find.byType(AddLogEntryScreen));

    final stored = (await parts.all()).single;
    expect(stored.id, partId);
    expect(stored.quantity, 1);

    final entry = (await LogRepository().forPrinter(printerId)).single;
    expect(entry.partId, partId);
    expect(entry.partQuantity, 2);
    expect(entry.partsUsed, '2 × Brass nozzle 0.4');
  });

  testWidgets('the shelf warns about low stock and restocking clears it',
      (tester) async {
    configurePhone(tester);

    final printers = PrinterRepository();
    await printers.insert(
      Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
    );
    final parts = PartRepository();
    await parts.insert(Part(
      name: 'Thermistor',
      quantity: 1,
      reorderLevel: 2,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    ));

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('1 spare part needs reordering'));

    await tapWhenReady(tester, find.byTooltip('More'));
    await settle(tester);
    await tapWhenReady(tester, find.text('Spare parts'));
    await pumpUntil(tester, find.text('Thermistor'));
    await settle(tester);

    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Thermistor'),
          matching: find.byType(Card),
        ),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await settle(tester);
    await tapWhenReady(tester, find.text('Restock 5'));
    await pumpUntil(tester, find.text('6'));
    await settle(tester);

    expect((await parts.all()).single.quantity, 6);
  });

  testWidgets('the tablet sidebar reaches the shelf', (tester) async {
    configureTablet(tester);

    final printers = PrinterRepository();
    await printers.insert(
      Printer(name: 'Voron', createdAt: DateTime(2026, 1, 1)),
    );
    await PartRepository().insert(Part(
      name: 'PTFE',
      quantity: 1,
      reorderLevel: 2,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    ));

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('Spare parts'));
    await settle(tester);

    // The two-pane shell lists the shelf beside the library, and flags it.
    expect(find.text('1'), findsWidgets);

    await tapWhenReady(tester, find.text('Spare parts'));
    await pumpUntil(tester, find.byType(PartsScreen));
    expect(find.text('PTFE'), findsOneWidget);
  });

  testWidgets('a never-done task ranks with the overdue ones', (tester) async {
    configurePhone(tester);

    final printers = PrinterRepository();
    final printerId = await printers.insert(
      Printer(
        name: 'Voron',
        totalPrintHours: 200,
        createdAt: DateTime(2026, 1, 1),
      ),
    );
    final tasks = TaskRepository();
    final definitions = await tasks.definitions();
    await tasks.assign(
      printerId: printerId,
      taskId: definitions.firstWhere((d) => d.name == 'Belts').id!,
      intervalHours: 100,
    );
    final fans = await tasks.assign(
      printerId: printerId,
      taskId: definitions.firstWhere((d) => d.name == 'Fans').id!,
      intervalHours: 1000,
    );
    await tasks.markDone(
      printerTaskId: fans,
      performedAt: DateTime(2026, 1, 1),
      hoursAtService: 0,
    );

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('NEEDS ATTENTION'));
    await tapWhenReady(tester, find.text('Voron'));
    await pumpUntil(tester, find.text('Never done'));
    await settle(tester);

    expect(
      tester.getTopLeft(find.text('Belts')).dy <
          tester.getTopLeft(find.text('Fans')).dy,
      isTrue,
      reason: 'a task that has never been done is fully overdue, not least urgent',
    );
  });

  testWidgets('a one-off job can be logged against a nozzle', (tester) async {
    configurePhone(tester);

    final printers = PrinterRepository();
    final printerId = await printers.insert(Printer(
      name: 'Snapmaker U1',
      totalPrintHours: 300,
      createdAt: DateTime(2026, 1, 1),
    ));
    final nozzles = NozzleRepository();
    await nozzles.insert(
      Nozzle(printerId: printerId, position: 1, totalPrintHours: 300),
    );
    final nozzleId = await nozzles.insert(Nozzle(
      printerId: printerId,
      position: 2,
      label: 'Hardened 0.6',
      totalPrintHours: 40,
    ));

    await tester.pumpWidget(const PrinterMaintenanceApp());
    await pumpUntil(tester, find.text('Snapmaker U1'));
    await tapWhenReady(tester, find.text('Snapmaker U1'));
    await pumpUntil(tester, find.text('Nothing scheduled'));
    await settle(tester);

    await tapWhenReady(
      tester,
      find.widgetWithText(FloatingActionButton, 'Log maintenance'),
    );
    await pumpUntil(tester, find.byType(AddLogEntryScreen));
    await settle(tester);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'What did you do?'),
      'Changed PTFE',
    );
    await settle(tester);

    // A one-off job can name its toolhead.
    await tester.tap(find.text('Whole printer'));
    await settle(tester);
    await tester.tap(find.text('Hardened 0.6').last);
    await settle(tester);

    final hoursField =
        find.widgetWithText(TextFormField, 'Nozzle hours at service');
    expect(hoursField, findsOneWidget);
    await tester.enterText(hoursField, '55');
    await settle(tester);

    await tester.tap(buttonIn(AddLogEntryScreen, FilledButton));
    await pumpUntilGone(tester, find.byType(AddLogEntryScreen));

    final updated = await nozzles.forPrinter(printerId);
    expect(updated[1].totalPrintHours, 55);
    expect((await printers.byId(printerId))!.totalPrintHours, 300);

    final entries = await LogRepository().forPrinter(printerId);
    expect(entries.single.nozzleId, nozzleId);
    expect(entries.single.nozzleLabel, 'Hardened 0.6');
  });
}
