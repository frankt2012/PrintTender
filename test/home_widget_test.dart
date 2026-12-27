import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_maintenance/data/models.dart';
import 'package:printer_maintenance/services/due_status.dart';
import 'package:printer_maintenance/services/home_widget.dart';

void main() {
  Printer printer(String name) => Printer(
        id: 1,
        name: name,
        createdAt: DateTime(2026, 1, 1),
      );

  AttentionItem attentionFor({
    required String taskName,
    required String printerName,
    required DueLevel level,
    String label = 'Overdue',
    double? progress,
    String? nozzleLabel,
  }) {
    return AttentionItem(
      printer: printer(printerName),
      schedule: PrinterTask(
        id: 1,
        printerId: 1,
        taskId: 1,
        taskName: taskName,
        nozzleLabel: nozzleLabel,
      ),
      info: DueInfo(level: level, label: label, progress: progress),
    );
  }

  test('snapshot counts overdue and due soon and caps the item list', () {
    final now = DateTime(2026, 12, 21, 9, 30);
    final attention = <AttentionItem>[
      attentionFor(
        taskName: 'Hotend silicone sock',
        printerName: 'Voron 2.4 350',
        level: DueLevel.overdue,
        label: 'Never done',
        progress: 1.0,
      ),
      attentionFor(
        taskName: 'Lead screws',
        printerName: 'Voron 2.4 350',
        level: DueLevel.dueSoon,
        label: 'Due soon',
        progress: 0.9,
      ),
      attentionFor(
        taskName: 'Nozzle',
        printerName: 'Prusa MK4S',
        level: DueLevel.dueSoon,
        label: 'Due soon',
        nozzleLabel: '0.4 mm brass',
        progress: 0.88,
      ),
      attentionFor(
        taskName: 'Belts',
        printerName: 'Bambu Lab X1 Carbon',
        level: DueLevel.overdue,
        progress: 1.2,
      ),
      attentionFor(
        taskName: 'Fans',
        printerName: 'Elegco Mars 4 Ultra',
        level: DueLevel.overdue,
        progress: 1.1,
      ),
    ];

    final snapshot = HomeWidgetSnapshot.fromAttention(
      attention: attention,
      hasSchedule: true,
      now: now,
    );

    expect(snapshot.updatedAtMillis, now.millisecondsSinceEpoch);
    expect(snapshot.overdue, 3);
    expect(snapshot.dueSoon, 2);
    expect(snapshot.hasSchedule, isTrue);
    expect(snapshot.items, hasLength(HomeWidgetService.maxItems));
    expect(snapshot.items.first.title, 'Hotend silicone sock');
    expect(snapshot.items.first.subtitle, 'Voron 2.4 350 · Never done');
    expect(snapshot.items.first.level, 'overdue');
    expect(snapshot.items[1].level, 'dueSoon');
    expect(snapshot.items[2].title, 'Nozzle · 0.4 mm brass');
  });

  test('an all-clear snapshot still records whether anything is scheduled', () {
    final withSchedule = HomeWidgetSnapshot.fromAttention(
      attention: const <AttentionItem>[],
      hasSchedule: true,
      now: DateTime(2026, 12, 21),
    );
    expect(withSchedule.overdue, 0);
    expect(withSchedule.dueSoon, 0);
    expect(withSchedule.items, isEmpty);
    expect(withSchedule.hasSchedule, isTrue);

    final empty = HomeWidgetSnapshot.fromAttention(
      attention: const <AttentionItem>[],
      hasSchedule: false,
    );
    expect(empty.hasSchedule, isFalse);
  });

  test('the payload carries the fields the Android widget parses', () {
    final snapshot = HomeWidgetSnapshot.fromAttention(
      attention: <AttentionItem>[
        attentionFor(
          taskName: 'Fans',
          printerName: 'K2 Plus',
          level: DueLevel.dueSoon,
          label: 'Due soon',
        ),
      ],
      hasSchedule: true,
      now: DateTime(2026, 12, 21, 10),
    );

    final decoded =
        jsonDecode(snapshot.toPayload()) as Map<String, Object?>;
    expect(decoded['updatedAt'], DateTime(2026, 12, 21, 10).millisecondsSinceEpoch);
    expect(decoded['overdue'], 0);
    expect(decoded['dueSoon'], 1);
    expect(decoded['hasSchedule'], true);
    final items = decoded['items'] as List<Object?>;
    expect(items, hasLength(1));
    expect((items.first as Map<String, Object?>)['title'], 'Fans');
    expect(
      (items.first as Map<String, Object?>)['subtitle'],
      'K2 Plus · Due soon',
    );
    expect((items.first as Map<String, Object?>)['level'], 'dueSoon');
  });
}
