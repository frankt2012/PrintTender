import 'package:flutter/foundation.dart';

DateTime? _parseDate(Object? value) {
  if (value == null) return null;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

String? _trimOrNull(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

// ---------------------------------------------------------------------------
// Printer
// ---------------------------------------------------------------------------

@immutable
class Printer {
  final int? id;
  final String name;
  final String? manufacturer;
  final String? model;
  final String? serialNumber;
  final DateTime? purchaseDate;
  final double totalPrintHours;
  final String? nozzleType;
  final String? nozzleSize;
  final String? buildPlate;
  final String? notes;
  final bool archived;

  /// Moonraker's base URL, e.g. `http://192.168.1.243:7125`. Null until the
  /// printer has been connected.
  final String? moonrakerUrl;

  /// Only needed when Moonraker asks for one (`force_logins`, or a client
  /// outside its trusted range). Sent as `X-Api-Key`, never in the URL.
  final String? moonrakerApiKey;

  /// When a sync last succeeded for this printer.
  final DateTime? lastSyncedAt;

  final DateTime createdAt;

  const Printer({
    this.id,
    required this.name,
    this.manufacturer,
    this.model,
    this.serialNumber,
    this.purchaseDate,
    this.totalPrintHours = 0,
    this.nozzleType,
    this.nozzleSize,
    this.buildPlate,
    this.notes,
    this.archived = false,
    this.moonrakerUrl,
    this.moonrakerApiKey,
    this.lastSyncedAt,
    required this.createdAt,
  });

  /// "Voron 2.4 (LDO)" — falls back to just the name.
  String get subtitle {
    final parts = <String>[
      if (_trimOrNull(manufacturer) != null) manufacturer!.trim(),
      if (_trimOrNull(model) != null) model!.trim(),
    ];
    return parts.join(' ');
  }

  /// "0.4 mm brass" — nozzle type and size, either of which may be missing.
  String get nozzleLabel =>
      [nozzleSize, nozzleType].where((v) => _trimOrNull(v) != null).map((v) => v!.trim()).join(' ');

  Printer copyWith({
    int? id,
    String? name,
    String? manufacturer,
    String? model,
    String? serialNumber,
    DateTime? purchaseDate,
    double? totalPrintHours,
    String? nozzleType,
    String? nozzleSize,
    String? buildPlate,
    String? notes,
    bool? archived,
    String? moonrakerUrl,
    bool clearMoonrakerUrl = false,
    String? moonrakerApiKey,
    bool clearMoonrakerApiKey = false,
    DateTime? lastSyncedAt,
    bool clearLastSyncedAt = false,
    DateTime? createdAt,
  }) {
    return Printer(
      id: id ?? this.id,
      name: name ?? this.name,
      manufacturer: manufacturer ?? this.manufacturer,
      model: model ?? this.model,
      serialNumber: serialNumber ?? this.serialNumber,
      purchaseDate: purchaseDate ?? this.purchaseDate,
      totalPrintHours: totalPrintHours ?? this.totalPrintHours,
      nozzleType: nozzleType ?? this.nozzleType,
      nozzleSize: nozzleSize ?? this.nozzleSize,
      buildPlate: buildPlate ?? this.buildPlate,
      notes: notes ?? this.notes,
      archived: archived ?? this.archived,
      moonrakerUrl:
          clearMoonrakerUrl ? null : (moonrakerUrl ?? this.moonrakerUrl),
      moonrakerApiKey: clearMoonrakerApiKey
          ? null
          : (moonrakerApiKey ?? this.moonrakerApiKey),
      lastSyncedAt:
          clearLastSyncedAt ? null : (lastSyncedAt ?? this.lastSyncedAt),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'name': name.trim(),
        'manufacturer': _trimOrNull(manufacturer),
        'model': _trimOrNull(model),
        'serial_number': _trimOrNull(serialNumber),
        'purchase_date': purchaseDate?.toIso8601String(),
        'total_print_hours': totalPrintHours,
        'nozzle_type': _trimOrNull(nozzleType),
        'nozzle_size': _trimOrNull(nozzleSize),
        'build_plate': _trimOrNull(buildPlate),
        'notes': _trimOrNull(notes),
        'archived': archived ? 1 : 0,
        'moonraker_url': _trimOrNull(moonrakerUrl),
        'moonraker_api_key': _trimOrNull(moonrakerApiKey),
        'last_synced_at': lastSyncedAt?.toIso8601String(),
        'created_at': createdAt.toIso8601String(),
      };

  factory Printer.fromMap(Map<String, Object?> map) => Printer(
        id: (map['id'] as num?)?.toInt(),
        name: (map['name'] as String?) ?? 'Unnamed printer',
        manufacturer: map['manufacturer'] as String?,
        model: map['model'] as String?,
        serialNumber: map['serial_number'] as String?,
        purchaseDate: _parseDate(map['purchase_date']),
        totalPrintHours: (map['total_print_hours'] as num?)?.toDouble() ?? 0,
        nozzleType: map['nozzle_type'] as String?,
        nozzleSize: map['nozzle_size'] as String?,
        buildPlate: map['build_plate'] as String?,
        notes: map['notes'] as String?,
        archived: ((map['archived'] as num?)?.toInt() ?? 0) == 1,
        moonrakerUrl: map['moonraker_url'] as String?,
        moonrakerApiKey: map['moonraker_api_key'] as String?,
        lastSyncedAt: _parseDate(map['last_synced_at']),
        createdAt: _parseDate(map['created_at']) ?? DateTime.now(),
      );
}

// ---------------------------------------------------------------------------
// Nozzle — one toolhead's nozzle on a multi-nozzle printer
// ---------------------------------------------------------------------------

@immutable
class Nozzle {
  final int? id;
  final int printerId;
  final int position;
  final String? label;
  final String? nozzleType;
  final String? nozzleSize;
  final double totalPrintHours;
  final String? notes;

  const Nozzle({
    this.id,
    required this.printerId,
    required this.position,
    this.label,
    this.nozzleType,
    this.nozzleSize,
    this.totalPrintHours = 0,
    this.notes,
  });

  /// "Nozzle 2", or the label when one is set.
  String get displayName {
    final trimmed = label?.trim() ?? '';
    return trimmed.isEmpty ? 'Nozzle $position' : trimmed;
  }

  /// "0.4 mm hardened steel", from whichever parts are set.
  String get specLabel => [nozzleSize, nozzleType]
      .where((v) => (v ?? '').trim().isNotEmpty)
      .map((v) => v!.trim())
      .join(' ');

  Nozzle copyWith({
    int? id,
    int? printerId,
    int? position,
    String? label,
    String? nozzleType,
    String? nozzleSize,
    double? totalPrintHours,
    String? notes,
  }) {
    return Nozzle(
      id: id ?? this.id,
      printerId: printerId ?? this.printerId,
      position: position ?? this.position,
      label: label ?? this.label,
      nozzleType: nozzleType ?? this.nozzleType,
      nozzleSize: nozzleSize ?? this.nozzleSize,
      totalPrintHours: totalPrintHours ?? this.totalPrintHours,
      notes: notes ?? this.notes,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'printer_id': printerId,
        'position': position,
        'label': _trimOrNull(label),
        'nozzle_type': _trimOrNull(nozzleType),
        'nozzle_size': _trimOrNull(nozzleSize),
        'total_print_hours': totalPrintHours,
        'notes': _trimOrNull(notes),
      };

  factory Nozzle.fromMap(Map<String, Object?> map) => Nozzle(
        id: (map['id'] as num?)?.toInt(),
        printerId: (map['printer_id'] as num?)?.toInt() ?? 0,
        position: (map['position'] as num?)?.toInt() ?? 1,
        label: map['label'] as String?,
        nozzleType: map['nozzle_type'] as String?,
        nozzleSize: map['nozzle_size'] as String?,
        totalPrintHours: (map['total_print_hours'] as num?)?.toDouble() ?? 0,
        notes: map['notes'] as String?,
      );
}

// ---------------------------------------------------------------------------
// MaintenanceTask — a reusable definition ("Replace nozzle")
// ---------------------------------------------------------------------------

@immutable
class MaintenanceTask {
  final int? id;
  final String name;
  final String? description;
  final double? intervalHours;
  final int? intervalDays;
  final int? intervalMonths;
  final String? category;
  final int sortOrder;
  final bool isDefault;

  const MaintenanceTask({
    this.id,
    required this.name,
    this.description,
    this.intervalHours,
    this.intervalDays,
    this.intervalMonths,
    this.category,
    this.sortOrder = 100,
    this.isDefault = false,
  });

  MaintenanceTask copyWith({
    int? id,
    String? name,
    String? description,
    double? intervalHours,
    int? intervalDays,
    int? intervalMonths,
    String? category,
    int? sortOrder,
    bool? isDefault,
  }) {
    return MaintenanceTask(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      intervalHours: intervalHours ?? this.intervalHours,
      intervalDays: intervalDays ?? this.intervalDays,
      intervalMonths: intervalMonths ?? this.intervalMonths,
      category: category ?? this.category,
      sortOrder: sortOrder ?? this.sortOrder,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'name': name.trim(),
        'description': _trimOrNull(description),
        'interval_hours': intervalHours,
        'interval_days': intervalDays,
        'interval_months': intervalMonths,
        'category': _trimOrNull(category),
        'sort_order': sortOrder,
        'is_default': isDefault ? 1 : 0,
      };

  factory MaintenanceTask.fromMap(Map<String, Object?> map) => MaintenanceTask(
        id: (map['id'] as num?)?.toInt(),
        name: (map['name'] as String?) ?? 'Task',
        description: map['description'] as String?,
        intervalHours: (map['interval_hours'] as num?)?.toDouble(),
        intervalDays: (map['interval_days'] as num?)?.toInt(),
        intervalMonths: (map['interval_months'] as num?)?.toInt(),
        category: map['category'] as String?,
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 100,
        isDefault: ((map['is_default'] as num?)?.toInt() ?? 0) == 1,
      );
}

// ---------------------------------------------------------------------------
// PrinterTask — a definition assigned to one printer, with its own schedule.
// Carries the joined task name/description so the UI needs no second query.
// ---------------------------------------------------------------------------

@immutable
class PrinterTask {
  final int? id;
  final int printerId;
  final int taskId;
  final double? intervalHours;
  final int? intervalDays;
  final int? intervalMonths;
  final DateTime? lastDoneAt;
  final double? lastDoneHours;
  final bool enabled;
  final String taskName;
  final String? taskDescription;

  /// Which nozzle this schedule belongs to; null means the whole printer.
  final int? nozzleId;

  /// "Nozzle 2" (or the nozzle's label), joined in for display.
  final String? nozzleLabel;

  /// While this is in the future the task is hidden from reminders.
  final DateTime? snoozedUntil;

  const PrinterTask({
    this.id,
    required this.printerId,
    required this.taskId,
    this.intervalHours,
    this.intervalDays,
    this.intervalMonths,
    this.lastDoneAt,
    this.lastDoneHours,
    this.enabled = true,
    required this.taskName,
    this.taskDescription,
    this.nozzleId,
    this.nozzleLabel,
    this.snoozedUntil,
  });

  PrinterTask copyWith({
    int? id,
    int? printerId,
    int? taskId,
    double? intervalHours,
    bool clearIntervalHours = false,
    int? intervalDays,
    bool clearIntervalDays = false,
    int? intervalMonths,
    bool clearIntervalMonths = false,
    DateTime? lastDoneAt,
    bool clearLastDoneAt = false,
    double? lastDoneHours,
    bool clearLastDoneHours = false,
    bool? enabled,
    String? taskName,
    String? taskDescription,
    int? nozzleId,
    bool clearNozzleId = false,
    DateTime? snoozedUntil,
    bool clearSnoozedUntil = false,
  }) {
    return PrinterTask(
      id: id ?? this.id,
      printerId: printerId ?? this.printerId,
      taskId: taskId ?? this.taskId,
      intervalHours:
          clearIntervalHours ? null : (intervalHours ?? this.intervalHours),
      intervalDays:
          clearIntervalDays ? null : (intervalDays ?? this.intervalDays),
      intervalMonths:
          clearIntervalMonths ? null : (intervalMonths ?? this.intervalMonths),
      lastDoneAt: clearLastDoneAt ? null : (lastDoneAt ?? this.lastDoneAt),
      lastDoneHours:
          clearLastDoneHours ? null : (lastDoneHours ?? this.lastDoneHours),
      enabled: enabled ?? this.enabled,
      taskName: taskName ?? this.taskName,
      taskDescription: taskDescription ?? this.taskDescription,
      nozzleId: clearNozzleId ? null : (nozzleId ?? this.nozzleId),
      // Display-only, and not a copyWith parameter: it comes from the join.
      nozzleLabel: nozzleLabel,
      snoozedUntil:
          clearSnoozedUntil ? null : (snoozedUntil ?? this.snoozedUntil),
    );
  }

  factory PrinterTask.fromMap(Map<String, Object?> map) => PrinterTask(
        id: (map['id'] as num?)?.toInt(),
        printerId: (map['printer_id'] as num?)?.toInt() ?? 0,
        taskId: (map['task_id'] as num?)?.toInt() ?? 0,
        intervalHours: (map['interval_hours'] as num?)?.toDouble(),
        intervalDays: (map['interval_days'] as num?)?.toInt(),
        intervalMonths: (map['interval_months'] as num?)?.toInt(),
        lastDoneAt: _parseDate(map['last_done_at']),
        lastDoneHours: (map['last_done_hours'] as num?)?.toDouble(),
        enabled: ((map['enabled'] as num?)?.toInt() ?? 1) == 1,
        taskName: (map['task_name'] as String?) ?? 'Task',
        taskDescription: map['task_description'] as String?,
        nozzleId: (map['nozzle_id'] as num?)?.toInt(),
        nozzleLabel: map['nozzle_label'] as String?,
        snoozedUntil: _parseDate(map['snoozed_until']),
      );
}

// ---------------------------------------------------------------------------
// LogEntry — a record of maintenance actually performed
// ---------------------------------------------------------------------------

@immutable
class LogEntry {
  final int? id;
  final int printerId;
  final int? printerTaskId;

  /// Which nozzle was serviced; null for a whole-printer job.
  final int? nozzleId;

  /// Joined in for display: "Nozzle 2".
  final String? nozzleLabel;

  /// The inventory part this job consumed, if one was picked.
  final int? partId;

  /// How many of it were used.
  final int? partQuantity;

  /// Joined in for display: "Brass nozzle 0.4".
  final String? partName;

  final String title;
  final DateTime performedAt;
  final double? hoursAtService;
  final String? partsUsed;
  final double? cost;
  final String? notes;
  final DateTime createdAt;

  const LogEntry({
    this.id,
    required this.printerId,
    this.printerTaskId,
    this.nozzleId,
    this.nozzleLabel,
    this.partId,
    this.partQuantity,
    this.partName,
    required this.title,
    required this.performedAt,
    this.hoursAtService,
    this.partsUsed,
    this.cost,
    this.notes,
    required this.createdAt,
  });

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'printer_id': printerId,
        'printer_task_id': printerTaskId,
        'nozzle_id': nozzleId,
        'part_id': partId,
        'part_quantity': partQuantity,
        'title': title.trim(),
        'performed_at': performedAt.toIso8601String(),
        'hours_at_service': hoursAtService,
        'parts_used': _trimOrNull(partsUsed),
        'cost': cost,
        'notes': _trimOrNull(notes),
        'created_at': createdAt.toIso8601String(),
      };

  factory LogEntry.fromMap(Map<String, Object?> map) => LogEntry(
        id: (map['id'] as num?)?.toInt(),
        printerId: (map['printer_id'] as num?)?.toInt() ?? 0,
        printerTaskId: (map['printer_task_id'] as num?)?.toInt(),
        nozzleId: (map['nozzle_id'] as num?)?.toInt(),
        nozzleLabel: map['nozzle_label'] as String?,
        partId: (map['part_id'] as num?)?.toInt(),
        partQuantity: (map['part_quantity'] as num?)?.toInt(),
        partName: map['part_name'] as String?,
        title: (map['title'] as String?) ?? 'Maintenance',
        performedAt: _parseDate(map['performed_at']) ?? DateTime.now(),
        hoursAtService: (map['hours_at_service'] as num?)?.toDouble(),
        partsUsed: map['parts_used'] as String?,
        cost: (map['cost'] as num?)?.toDouble(),
        notes: map['notes'] as String?,
        createdAt: _parseDate(map['created_at']) ?? DateTime.now(),
      );
}

// ---------------------------------------------------------------------------
// PrintJob — a job Moonraker's history remembers
// ---------------------------------------------------------------------------

@immutable
class PrintJob {
  final int? id;
  final int printerId;

  /// Moonraker's own job id, which is what makes a job unique per printer.
  /// After a factory reset reuses an id, older stored rows are re-keyed with
  /// an archived suffix so both prints stay distinct.
  final String jobId;
  final String filename;
  final String status;
  final DateTime? startedAt;
  final DateTime? endedAt;

  /// Print time only; [totalDuration] also counts pauses and pre-print work.
  final double printDuration;
  final double totalDuration;

  /// Filament in millimetres, as Klipper reports it.
  final double filamentUsed;
  final DateTime syncedAt;

  const PrintJob({
    this.id,
    required this.printerId,
    required this.jobId,
    required this.filename,
    required this.status,
    this.startedAt,
    this.endedAt,
    this.printDuration = 0,
    this.totalDuration = 0,
    this.filamentUsed = 0,
    required this.syncedAt,
  });

  /// The last path component, which is what the file was called.
  String get displayName {
    final parts = filename.split('/');
    return parts.isEmpty ? filename : parts.last;
  }

  bool get isCompleted => status.toLowerCase() == 'completed';

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'printer_id': printerId,
        'job_id': jobId,
        'filename': filename,
        'status': status,
        'started_at': startedAt?.toIso8601String(),
        'ended_at': endedAt?.toIso8601String(),
        'print_duration': printDuration,
        'total_duration': totalDuration,
        'filament_used': filamentUsed,
        'synced_at': syncedAt.toIso8601String(),
      };

  factory PrintJob.fromMap(Map<String, Object?> map) => PrintJob(
        id: (map['id'] as num?)?.toInt(),
        printerId: (map['printer_id'] as num?)?.toInt() ?? 0,
        jobId: (map['job_id'] as String?) ?? '',
        filename: (map['filename'] as String?) ?? '',
        status: (map['status'] as String?) ?? 'unknown',
        startedAt: _parseDate(map['started_at']),
        endedAt: _parseDate(map['ended_at']),
        printDuration: (map['print_duration'] as num?)?.toDouble() ?? 0,
        totalDuration: (map['total_duration'] as num?)?.toDouble() ?? 0,
        filamentUsed: (map['filament_used'] as num?)?.toDouble() ?? 0,
        syncedAt: _parseDate(map['synced_at']) ?? DateTime.now(),
      );
}

// ---------------------------------------------------------------------------
// Part — a spare kept on the shelf
// ---------------------------------------------------------------------------

@immutable
class Part {
  final int? id;
  final String name;
  final String? category;

  /// How many are on the shelf. Never negative.
  final int quantity;

  /// At or below this the part is flagged for reordering.
  final int reorderLevel;
  final double? unitCost;
  final String? supplier;
  final String? location;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Part({
    this.id,
    required this.name,
    this.category,
    this.quantity = 0,
    this.reorderLevel = 0,
    this.unitCost,
    this.supplier,
    this.location,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isLowStock => quantity <= reorderLevel;

  /// What the shelf holds, in the words the list uses: "3 left" or "Out".
  String get stockLabel => quantity <= 0 ? 'Out of stock' : '$quantity left';

  Part copyWith({
    int? id,
    String? name,
    String? category,
    int? quantity,
    int? reorderLevel,
    double? unitCost,
    bool clearUnitCost = false,
    String? supplier,
    String? location,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Part(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      reorderLevel: reorderLevel ?? this.reorderLevel,
      unitCost: clearUnitCost ? null : (unitCost ?? this.unitCost),
      supplier: supplier ?? this.supplier,
      location: location ?? this.location,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        if (id != null) 'id': id,
        'name': name.trim(),
        'category': _trimOrNull(category),
        'quantity': quantity < 0 ? 0 : quantity,
        'reorder_level': reorderLevel < 0 ? 0 : reorderLevel,
        'unit_cost': unitCost,
        'supplier': _trimOrNull(supplier),
        'location': _trimOrNull(location),
        'notes': _trimOrNull(notes),
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Part.fromMap(Map<String, Object?> map) => Part(
        id: (map['id'] as num?)?.toInt(),
        name: (map['name'] as String?) ?? 'Part',
        category: map['category'] as String?,
        quantity: (map['quantity'] as num?)?.toInt() ?? 0,
        reorderLevel: (map['reorder_level'] as num?)?.toInt() ?? 0,
        unitCost: (map['unit_cost'] as num?)?.toDouble(),
        supplier: map['supplier'] as String?,
        location: map['location'] as String?,
        notes: map['notes'] as String?,
        createdAt: _parseDate(map['created_at']) ?? DateTime.now(),
        updatedAt: _parseDate(map['updated_at']) ?? DateTime.now(),
      );
}
