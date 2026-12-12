import 'package:intl/intl.dart';

import '../data/models.dart';

/// Spreadsheet exports: plain RFC 4180 CSV, CRLF line endings and a trailing
/// newline, which is what Excel and Numbers both expect.
///
/// Deliberately free of file and share plumbing so the formatting can be tested
/// without a platform; `backup_io.dart` writes the file.
class CsvExport {
  static final DateFormat _date = DateFormat('yyyy-MM-dd');
  static final NumberFormat _hours = NumberFormat('0.##');
  static final NumberFormat _money = NumberFormat('0.00');

  /// One row per maintenance job, oldest last, with the printer and the part
  /// resolved to names a spreadsheet can group by.
  static String history(List<LogEntry> entries, Map<int, String> printerNames) {
    final rows = <List<String>>[
      <String>[
        'Date',
        'Printer',
        'Task',
        'Nozzle',
        'Hours at service',
        'Part',
        'Quantity',
        'Parts used',
        'Cost',
        'Notes',
      ],
      for (final entry in entries)
        <String>[
          _date.format(entry.performedAt),
          printerNames[entry.printerId] ?? '',
          entry.title,
          entry.nozzleLabel ?? '',
          entry.hoursAtService == null ? '' : _hours.format(entry.hoursAtService),
          entry.partName ?? '',
          entry.partQuantity?.toString() ?? '',
          entry.partsUsed ?? '',
          entry.cost == null ? '' : _money.format(entry.cost),
          entry.notes ?? '',
        ],
    ];
    return _render(rows);
  }

  /// The shelf as it stands, with what it would cost to refill to the reorder
  /// level left out on purpose: this is a stock list, not a shopping list.
  static String inventory(List<Part> parts) {
    final rows = <List<String>>[
      <String>[
        'Name',
        'Category',
        'Quantity',
        'Reorder at',
        'Unit cost',
        'Supplier',
        'Location',
        'Notes',
        'Updated',
      ],
      for (final part in parts)
        <String>[
          part.name,
          part.category ?? '',
          part.quantity.toString(),
          part.reorderLevel.toString(),
          part.unitCost == null ? '' : _money.format(part.unitCost),
          part.supplier ?? '',
          part.location ?? '',
          part.notes ?? '',
          _date.format(part.updatedAt),
        ],
    ];
    return _render(rows);
  }

  /// The date a file name should carry, from the moment of export.
  static String fileDate(DateTime now) => _date.format(now);

  static String _render(List<List<String>> rows) {
    final buffer = StringBuffer();
    for (final row in rows) {
      buffer.write(row.map(_field).join(','));
      buffer.write('\r\n');
    }
    return buffer.toString();
  }

  /// Quotes a field when it contains a comma, a quote or a line break, and
  /// doubles any quotes inside it.
  static String _field(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r') ||
        value != value.trim();
    if (!needsQuotes) return value;
    return '"${value.replaceAll('"', '""')}"';
  }
}
