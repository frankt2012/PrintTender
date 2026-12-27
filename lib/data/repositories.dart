import 'package:sqflite/sqflite.dart' show ConflictAlgorithm;

import 'database.dart';
import 'models.dart';

// ---------------------------------------------------------------------------
// Printers
// ---------------------------------------------------------------------------

class PrinterRepository {
  final AppDatabase _store = AppDatabase.instance;

  Future<List<Printer>> all({bool includeArchived = false}) async {
    final db = await _store.database;
    final rows = await db.query(
      'printers',
      where: includeArchived ? null : 'archived = 0',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Printer.fromMap).toList();
  }

  Future<Printer?> byId(int id) async {
    final db = await _store.database;
    final rows = await db.query(
      'printers',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Printer.fromMap(rows.first);
  }

  Future<int> insert(Printer printer) async {
    final db = await _store.database;
    return db.insert('printers', printer.toMap());
  }

  Future<void> update(Printer printer) async {
    assert(printer.id != null, 'Cannot update a printer without an id');
    final db = await _store.database;
    await db.update(
      'printers',
      printer.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[printer.id],
    );
  }

  Future<void> delete(int id) async {
    final db = await _store.database;
    await db.delete('printers', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<void> setPrintHours(int id, double hours) async {
    final db = await _store.database;
    await db.update(
      'printers',
      <String, Object?>{'total_print_hours': hours},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Stores the address a sync actually succeeded against, which is how a
  /// printer found on Fluidd's 4408 ends up remembered there.
  Future<void> setMoonrakerUrl(int id, String? url) async {
    final db = await _store.database;
    await db.update(
      'printers',
      <String, Object?>{'moonraker_url': url},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// The address and key belong together: changing one always says what the
  /// other is, so a half-updated connection cannot be left behind.
  Future<void> setMoonrakerConnection(
    int id, {
    required String? url,
    required String? apiKey,
  }) async {
    final db = await _store.database;
    await db.update(
      'printers',
      <String, Object?>{
        'moonraker_url': url,
        'moonraker_api_key': apiKey,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> setLastSyncedAt(int id, DateTime? at) async {
    final db = await _store.database;
    await db.update(
      'printers',
      <String, Object?>{'last_synced_at': at?.toIso8601String()},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }
}

// ---------------------------------------------------------------------------
// Nozzles — one per toolhead on a multi-nozzle printer
// ---------------------------------------------------------------------------

class NozzleRepository {
  final AppDatabase _store = AppDatabase.instance;

  Future<List<Nozzle>> forPrinter(int printerId) async {
    final db = await _store.database;
    final rows = await db.query(
      'nozzles',
      where: 'printer_id = ?',
      whereArgs: <Object?>[printerId],
      orderBy: 'position ASC',
    );
    return rows.map(Nozzle.fromMap).toList();
  }

  Future<int> insert(Nozzle nozzle) async {
    final db = await _store.database;
    return db.insert('nozzles', nozzle.toMap());
  }

  Future<void> update(Nozzle nozzle) async {
    assert(nozzle.id != null, 'Cannot update a nozzle without an id');
    final db = await _store.database;
    await db.update(
      'nozzles',
      nozzle.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[nozzle.id],
    );
  }

  Future<void> delete(int id) async {
    final db = await _store.database;
    await db.delete('nozzles', where: 'id = ?', whereArgs: <Object?>[id]);
  }
}

// ---------------------------------------------------------------------------
// Task definitions + per-printer schedules
// ---------------------------------------------------------------------------

class TaskRepository {
  final AppDatabase _store = AppDatabase.instance;

  Future<List<MaintenanceTask>> definitions() async {
    final db = await _store.database;
    final rows = await db.query(
      'tasks',
      orderBy: 'sort_order ASC, name COLLATE NOCASE ASC',
    );
    return rows.map(MaintenanceTask.fromMap).toList();
  }

  /// The eight starter jobs a new printer can be seeded with.
  Future<List<MaintenanceTask>> defaultDefinitions() async {
    final db = await _store.database;
    final rows = await db.query(
      'tasks',
      where: 'is_default = 1',
      orderBy: 'sort_order ASC',
    );
    return rows.map(MaintenanceTask.fromMap).toList();
  }

  Future<int> insertDefinition(MaintenanceTask task) async {
    final db = await _store.database;
    return db.insert('tasks', task.toMap());
  }

  Future<void> updateDefinition(MaintenanceTask task) async {
    assert(task.id != null, 'Cannot update a task definition without an id');
    final db = await _store.database;
    await db.update(
      'tasks',
      task.toMap(),
      where: 'id = ?',
      whereArgs: <Object?>[task.id],
    );
  }

  Future<void> deleteDefinition(int id) async {
    final db = await _store.database;
    await db.delete('tasks', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  /// Tasks assigned to a printer, with the definition joined in.
  Future<List<PrinterTask>> schedulesFor(int printerId) async {
    final db = await _store.database;
    final rows = await db.rawQuery(
      '''
      SELECT pt.*, t.name AS task_name, t.description AS task_description,
             CASE
               WHEN pt.nozzle_id IS NULL THEN NULL
               WHEN TRIM(COALESCE(n.label, '')) = '' THEN 'Nozzle ' || n.position
               ELSE TRIM(n.label)
             END AS nozzle_label
      FROM printer_tasks pt
      JOIN tasks t ON t.id = pt.task_id
      LEFT JOIN nozzles n ON n.id = pt.nozzle_id
      WHERE pt.printer_id = ?
      ORDER BY t.name COLLATE NOCASE ASC
      ''',
      <Object?>[printerId],
    );
    return rows.map(PrinterTask.fromMap).toList();
  }

  Future<bool> isAssigned(int printerId, int taskId) async {
    final db = await _store.database;
    final rows = await db.query(
      'printer_tasks',
      columns: <String>['id'],
      where: 'printer_id = ? AND task_id = ?',
      whereArgs: <Object?>[printerId, taskId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<int> assign({
    required int printerId,
    required int taskId,
    double? intervalHours,
    int? intervalDays,
    int? intervalMonths,
    int? nozzleId,
  }) async {
    final db = await _store.database;
    return db.insert('printer_tasks', <String, Object?>{
      'printer_id': printerId,
      'task_id': taskId,
      'nozzle_id': nozzleId,
      'interval_hours': intervalHours,
      'interval_days': intervalDays,
      'interval_months': intervalMonths,
      'enabled': 1,
    });
  }

  /// Hides a schedule from the dashboard and reminders until [until]. The
  /// schedule keeps its intervals; only its due state is suppressed.
  Future<void> snooze(int id, DateTime until) async {
    final db = await _store.database;
    await db.update(
      'printer_tasks',
      <String, Object?>{'snoozed_until': until.toIso8601String()},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> clearSnooze(int id) async {
    final db = await _store.database;
    await db.update(
      'printer_tasks',
      <String, Object?>{'snoozed_until': null},
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Assigns every default task to a printer with the clock starting now, so a
  /// freshly added machine does not open with a board full of overdue jobs.
  Future<void> seedDefaultSchedules({
    required int printerId,
    required DateTime at,
    required double hours,
  }) async {
    final tasks = await defaultDefinitions();
    if (tasks.isEmpty) return;
    final db = await _store.database;
    final batch = db.batch();
    for (final task in tasks) {
      batch.insert('printer_tasks', <String, Object?>{
        'printer_id': printerId,
        'task_id': task.id,
        'interval_hours': task.intervalHours,
        'interval_days': task.intervalDays,
        'interval_months': task.intervalMonths,
        'last_done_at': at.toIso8601String(),
        'last_done_hours': hours,
        'enabled': 1,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<void> updateSchedule(PrinterTask schedule) async {
    assert(schedule.id != null, 'Cannot update a schedule without an id');
    final db = await _store.database;
    await db.update(
      'printer_tasks',
      <String, Object?>{
        'interval_hours': schedule.intervalHours,
        'interval_days': schedule.intervalDays,
        'interval_months': schedule.intervalMonths,
        'last_done_at': schedule.lastDoneAt?.toIso8601String(),
        'last_done_hours': schedule.lastDoneHours,
        'enabled': schedule.enabled ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: <Object?>[schedule.id],
    );
  }

  Future<void> removeSchedule(int id) async {
    final db = await _store.database;
    await db.delete(
      'printer_tasks',
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  Future<void> markDone({
    required int printerTaskId,
    required DateTime performedAt,
    double? hoursAtService,
  }) async {
    final db = await _store.database;
    await db.update(
      'printer_tasks',
      <String, Object?>{
        'last_done_at': performedAt.toIso8601String(),
        'last_done_hours': hoursAtService,
      },
      where: 'id = ?',
      whereArgs: <Object?>[printerTaskId],
    );
  }
}

// ---------------------------------------------------------------------------
// Maintenance log
// ---------------------------------------------------------------------------

class LogRepository {
  final AppDatabase _store = AppDatabase.instance;

  Future<List<LogEntry>> forPrinter(int printerId) async {
    final db = await _store.database;
    final rows = await db.rawQuery(
      '''
      SELECT l.*, p.name AS part_name,
             CASE
               WHEN l.nozzle_id IS NULL THEN NULL
               WHEN TRIM(COALESCE(n.label, '')) = '' THEN 'Nozzle ' || n.position
               ELSE TRIM(n.label)
             END AS nozzle_label
      FROM log_entries l
      LEFT JOIN nozzles n ON n.id = l.nozzle_id
      LEFT JOIN parts p ON p.id = l.part_id
      WHERE l.printer_id = ?
      ORDER BY l.performed_at DESC, l.id DESC
      ''',
      <Object?>[printerId],
    );
    return rows.map(LogEntry.fromMap).toList();
  }

  Future<List<LogEntry>> recent({int limit = 20}) async {
    final db = await _store.database;
    final rows = await db.rawQuery(
      '''
      SELECT l.*, p.name AS part_name,
             CASE
               WHEN l.nozzle_id IS NULL THEN NULL
               WHEN TRIM(COALESCE(n.label, '')) = '' THEN 'Nozzle ' || n.position
               ELSE TRIM(n.label)
             END AS nozzle_label
      FROM log_entries l
      LEFT JOIN nozzles n ON n.id = l.nozzle_id
      LEFT JOIN parts p ON p.id = l.part_id
      ORDER BY l.performed_at DESC, l.id DESC
      LIMIT ?
      ''',
      <Object?>[limit],
    );
    return rows.map(LogEntry.fromMap).toList();
  }

  /// Every job ever logged, newest first. Used by the CSV export, so it must
  /// not silently truncate.
  Future<List<LogEntry>> all() async {
    final db = await _store.database;
    final rows = await db.rawQuery(
      '''
      SELECT l.*, p.name AS part_name,
             CASE
               WHEN l.nozzle_id IS NULL THEN NULL
               WHEN TRIM(COALESCE(n.label, '')) = '' THEN 'Nozzle ' || n.position
               ELSE TRIM(n.label)
             END AS nozzle_label
      FROM log_entries l
      LEFT JOIN nozzles n ON n.id = l.nozzle_id
      LEFT JOIN parts p ON p.id = l.part_id
      ORDER BY l.performed_at DESC, l.id DESC
      ''',
    );
    return rows.map(LogEntry.fromMap).toList();
  }

  Future<int> insert(LogEntry entry) async {
    final db = await _store.database;
    return db.insert('log_entries', entry.toMap());
  }

  Future<void> delete(int id) async {
    final db = await _store.database;
    await db.delete('log_entries', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<double> totalCost({int? printerId}) async {
    final db = await _store.database;
    final rows = await db.rawQuery(
      printerId == null
          ? 'SELECT COALESCE(SUM(cost), 0) AS total FROM log_entries'
          : 'SELECT COALESCE(SUM(cost), 0) AS total FROM log_entries WHERE printer_id = ?',
      printerId == null ? null : <Object?>[printerId],
    );
    return (rows.first['total'] as num?)?.toDouble() ?? 0;
  }
}

// ---------------------------------------------------------------------------
// Print jobs — the printer's own history, mirrored locally
// ---------------------------------------------------------------------------

/// What one batch of mirrored print jobs changed.
class PrintJobUpsertResult {
  const PrintJobUpsertResult({
    required this.newJobs,
    required this.archivedJobs,
  });

  /// Incoming jobs that were not already stored.
  final int newJobs;

  /// Older stored jobs set aside because Moonraker reused their job ids for
  /// genuinely different prints (a factory reset or cleared history).
  final int archivedJobs;
}

class PrintJobRepository {
  final AppDatabase _store = AppDatabase.instance;

  Future<List<PrintJob>> forPrinter(int printerId, {int limit = 100}) async {
    final db = await _store.database;
    final rows = await db.query(
      'print_jobs',
      where: 'printer_id = ?',
      whereArgs: <Object?>[printerId],
      orderBy: 'ended_at DESC, print_jobs.rowid DESC',
      limit: limit,
    );
    return rows.map(PrintJob.fromMap).toList();
  }

  Future<int> countForPrinter(int printerId) async {
    final db = await _store.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM print_jobs WHERE printer_id = ?',
      <Object?>[printerId],
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  /// Writes what the printer reported, keyed on its own job id so repeated
  /// syncs update rather than duplicate.
  ///
  /// A factory reset (or cleared Moonraker history) restarts job ids from
  /// `000001`, so a familiar id can belong to a completely different print.
  /// The stored row is compared by start/end time and filename; when it is a
  /// different print, the old row is moved to a unique archived id before the
  /// incoming job takes its natural id. Nothing already mirrored is lost.
  Future<PrintJobUpsertResult> upsertAll(
    int printerId,
    List<PrintJob> jobs,
  ) async {
    if (jobs.isEmpty) {
      return const PrintJobUpsertResult(newJobs: 0, archivedJobs: 0);
    }
    final db = await _store.database;
    final rows = await db.query(
      'print_jobs',
      where: 'printer_id = ?',
      whereArgs: <Object?>[printerId],
    );
    final stored = <String, PrintJob>{
      for (final row in rows)
        (row['job_id'] as String): PrintJob.fromMap(row),
    };
    final usedIds = <String>{
      ...stored.keys,
      ...jobs.map((job) => job.jobId),
    };

    var newJobs = 0;
    var archivedJobs = 0;
    final batch = db.batch();
    for (final job in jobs) {
      final existing = stored[job.jobId];
      if (existing == null) {
        newJobs++;
        batch.insert(
          'print_jobs',
          job.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        stored[job.jobId] = job;
        continue;
      }

      if (_isSamePrint(existing, job)) {
        batch.insert(
          'print_jobs',
          job.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        stored[job.jobId] = job;
        continue;
      }

      // Reused job id for a different print: keep the old row under an
      // archived key, then store the new print under its natural id.
      final archivedId = _archivedJobId(existing, usedIds);
      usedIds.add(archivedId);
      batch.update(
        'print_jobs',
        <String, Object?>{'job_id': archivedId},
        where: 'id = ?',
        whereArgs: <Object?>[existing.id],
      );
      batch.insert(
        'print_jobs',
        job.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      stored[job.jobId] = job;
      newJobs++;
      archivedJobs++;
    }
    await batch.commit(noResult: true);

    return PrintJobUpsertResult(newJobs: newJobs, archivedJobs: archivedJobs);
  }

  /// Whether two rows with the same job id describe the same print. Moonraker
  /// updates a job under one id, so its start/end time and filename stay put;
  /// a different start time means the id was reused after a history reset.
  static bool _isSamePrint(PrintJob a, PrintJob b) {
    const tolerance = Duration(seconds: 60);
    if (a.startedAt != null || b.startedAt != null) {
      if (a.startedAt == null || b.startedAt == null) return false;
      if (a.startedAt!.difference(b.startedAt!).abs() > tolerance) return false;
    }
    if (a.endedAt != null || b.endedAt != null) {
      if (a.endedAt == null || b.endedAt == null) return false;
      if (a.endedAt!.difference(b.endedAt!).abs() > tolerance) return false;
    }
    return a.filename == b.filename;
  }

  static String _archivedJobId(PrintJob existing, Set<String> usedIds) {
    final stamp = existing.startedAt?.millisecondsSinceEpoch ??
        existing.endedAt?.millisecondsSinceEpoch ??
        existing.syncedAt.millisecondsSinceEpoch;
    var candidate = '${existing.jobId}~old~$stamp';
    var suffix = 1;
    while (usedIds.contains(candidate)) {
      suffix++;
      candidate = '${existing.jobId}~old~${stamp}_$suffix';
    }
    return candidate;
  }

  Future<void> clearForPrinter(int printerId) async {
    final db = await _store.database;
    await db.delete(
      'print_jobs',
      where: 'printer_id = ?',
      whereArgs: <Object?>[printerId],
    );
  }
}

// ---------------------------------------------------------------------------
// Spare parts — the shelf
// ---------------------------------------------------------------------------

class PartRepository {
  final AppDatabase _store = AppDatabase.instance;

  Future<List<Part>> all() async {
    final db = await _store.database;
    final rows = await db.query(
      'parts',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Part.fromMap).toList();
  }

  Future<List<Part>> lowStock() async {
    final db = await _store.database;
    final rows = await db.query(
      'parts',
      where: 'quantity <= reorder_level',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Part.fromMap).toList();
  }

  Future<Part?> byId(int id) async {
    final db = await _store.database;
    final rows = await db.query(
      'parts',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Part.fromMap(rows.first);
  }

  Future<int> insert(Part part) async {
    final db = await _store.database;
    return db.insert('parts', part.toMap());
  }

  Future<void> update(Part part) async {
    assert(part.id != null, 'Cannot update a part without an id');
    final db = await _store.database;
    await db.update(
      'parts',
      part.toMap()..['updated_at'] = DateTime.now().toIso8601String(),
      where: 'id = ?',
      whereArgs: <Object?>[part.id],
    );
  }

  Future<void> delete(int id) async {
    final db = await _store.database;
    await db.delete('parts', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  /// Takes [quantity] off the shelf, never below zero.
  Future<void> consume(int id, int quantity) async {
    if (quantity <= 0) return;
    final db = await _store.database;
    final rows = await db.query(
      'parts',
      columns: <String>['quantity'],
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final left = ((rows.first['quantity'] as num?)?.toInt() ?? 0) - quantity;
    await db.update(
      'parts',
      <String, Object?>{
        'quantity': left < 0 ? 0 : left,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  /// Puts [quantity] back on the shelf.
  Future<void> restock(int id, int quantity) async {
    if (quantity <= 0) return;
    final db = await _store.database;
    final rows = await db.query(
      'parts',
      columns: <String>['quantity'],
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final total = ((rows.first['quantity'] as num?)?.toInt() ?? 0) + quantity;
    await db.update(
      'parts',
      <String, Object?>{
        'quantity': total,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }
}
