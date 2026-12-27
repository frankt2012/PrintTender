import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/repositories.dart';
import 'due_status.dart';

/// One line of the widget's attention list.
@immutable
class HomeWidgetItem {
  const HomeWidgetItem({
    required this.title,
    required this.subtitle,
    required this.level,
  });

  /// Task name, with the nozzle label appended when the task belongs to one.
  final String title;

  /// "Printer · Overdue" (or the due label, e.g. "Never done").
  final String subtitle;

  /// "overdue" or "dueSoon" — the widget colours its side bar from this.
  final String level;

  Map<String, Object?> toJson() => <String, Object?>{
        'title': title,
        'subtitle': subtitle,
        'level': level,
      };
}

/// The compact snapshot cached by the Android home-screen widget.
@immutable
class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.updatedAtMillis,
    required this.overdue,
    required this.dueSoon,
    required this.hasSchedule,
    required this.items,
  });

  final int updatedAtMillis;
  final int overdue;
  final int dueSoon;

  /// Whether the workshop has any scheduled task at all. Distinguishes
  /// "all caught up" from "nothing set up yet".
  final bool hasSchedule;

  /// The most urgent items, capped at [HomeWidgetService.maxItems].
  final List<HomeWidgetItem> items;

  /// Builds a snapshot from the dashboard's attention list, which holds every
  /// overdue and due-soon schedule sorted most urgent first.
  factory HomeWidgetSnapshot.fromAttention({
    required List<AttentionItem> attention,
    required bool hasSchedule,
    DateTime? now,
    int maxItems = HomeWidgetService.maxItems,
  }) {
    var overdue = 0;
    var dueSoon = 0;
    for (final item in attention) {
      if (item.info.level == DueLevel.overdue) {
        overdue++;
      } else if (item.info.level == DueLevel.dueSoon) {
        dueSoon++;
      }
    }

    final items = <HomeWidgetItem>[];
    for (final item in attention.take(maxItems)) {
      final nozzle = item.schedule.nozzleLabel;
      final title = nozzle == null || nozzle.trim().isEmpty
          ? item.schedule.taskName
          : '${item.schedule.taskName} · ${nozzle.trim()}';
      items.add(
        HomeWidgetItem(
          title: title,
          subtitle: '${item.printer.name} · ${item.info.label}',
          level: item.info.level == DueLevel.overdue ? 'overdue' : 'dueSoon',
        ),
      );
    }

    final stamp = now ?? DateTime.now();
    return HomeWidgetSnapshot(
      updatedAtMillis: stamp.millisecondsSinceEpoch,
      overdue: overdue,
      dueSoon: dueSoon,
      hasSchedule: hasSchedule,
      items: items,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'updatedAt': updatedAtMillis,
        'overdue': overdue,
        'dueSoon': dueSoon,
        'hasSchedule': hasSchedule,
        'items': <Map<String, Object?>>[for (final item in items) item.toJson()],
      };

  String toPayload() => jsonEncode(toJson());
}

/// Keeps the Android home-screen widget's cached snapshot current.
///
/// The plugin-free platform channel is handled in `MainActivity`: it stores the
/// JSON in SharedPreferences and tells [HomeWidgetProvider] to redraw every
/// placed widget. Everywhere but Android this is a no-op.
class HomeWidgetService {
  HomeWidgetService._();

  static final HomeWidgetService instance = HomeWidgetService._();

  static const MethodChannel _channel = MethodChannel(
    'printer_maintenance/widget',
  );

  /// How many attention rows the snapshot carries; the widget itself shows
  /// fewer when it is small.
  static const int maxItems = 4;

  final PrinterRepository _printers = PrinterRepository();
  final TaskRepository _tasks = TaskRepository();
  final NozzleRepository _nozzles = NozzleRepository();

  bool get _supported =>
      !kIsWeb && Platform.isAndroid;

  /// Reads every printer's schedules, computes what needs attention and pushes
  /// the snapshot to the widget. Best-effort: a widget that cannot update must
  /// never break the dashboard.
  Future<void> refresh() async {
    if (!_supported) return;
    try {
      final printers = await _printers.all();
      final attention = <AttentionItem>[];
      var hasSchedule = false;

      for (final printer in printers) {
        final id = printer.id;
        if (id == null) continue;
        final schedules = await _tasks.schedulesFor(id);
        final nozzles = await _nozzles.forPrinter(id);
        final nozzleHours = <int, double>{
          for (final nozzle in nozzles)
            if (nozzle.id != null) nozzle.id!: nozzle.totalPrintHours,
        };
        if (schedules.isNotEmpty) hasSchedule = true;
        for (final schedule in schedules) {
          final info = DueStatus.evaluate(
            printer: printer,
            schedule: schedule,
            nozzleHours: schedule.nozzleId == null
                ? null
                : nozzleHours[schedule.nozzleId],
          );
          if (info.level == DueLevel.overdue ||
              info.level == DueLevel.dueSoon) {
            attention.add(
              AttentionItem(printer: printer, schedule: schedule, info: info),
            );
          }
        }
      }

      attention.sort((a, b) {
        final pa = a.info.progress ?? 1.0;
        final pb = b.info.progress ?? 1.0;
        return pb.compareTo(pa);
      });

      final snapshot = HomeWidgetSnapshot.fromAttention(
        attention: attention,
        hasSchedule: hasSchedule,
      );
      await _channel.invokeMethod<void>(
        'update',
        <String, Object?>{'payload': snapshot.toPayload()},
      );
    } catch (error) {
      debugPrint('Home widget: update skipped ($error)');
    }
  }
}
