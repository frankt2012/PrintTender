import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/repositories.dart';
import 'moonraker.dart';

/// How the sync reaches a printer: the address as stored, and the API key to
/// send with it (null for a trusted-LAN Moonraker).
typedef MoonrakerConnector = Future<MoonrakerClient> Function(
  String address,
  String? apiKey,
);

/// What one sync did, for the snackbar that follows it.
class SyncOutcome {
  const SyncOutcome({
    required this.printer,
    required this.newJobs,
    required this.odometerMoved,
    required this.hours,
    required this.jobCount,
  });

  /// The printer as it stands after the sync.
  final Printer printer;
  final int newJobs;

  /// Whether the machine's own total was higher than the one we had.
  final bool odometerMoved;
  final double hours;

  /// Total jobs stored for this printer, not just the new ones.
  final int jobCount;

  String get summary {
    final parts = <String>[
      if (newJobs == 1) '1 new print' else '$newJobs new prints',
      if (odometerMoved) 'odometer now ${hours.toStringAsFixed(1)} h',
    ];
    return parts.join(' · ');
  }
}

/// Pulls a printer's figures from Moonraker into the database.
///
/// The odometer only ever moves forward: Moonraker's total is the sum of the
/// jobs it still remembers, which is less than a machine's real lifetime as
/// soon as its history is cleared, and the number the user typed in is the
/// authority until the printer reports something higher.
class PrinterSyncService {
  PrinterSyncService({MoonrakerConnector? connect})
      : _connect = connect ??
            ((address, apiKey) => MoonrakerClient.connect(address, apiKey: apiKey));

  final MoonrakerConnector _connect;
  final PrinterRepository _printers = PrinterRepository();
  final PrintJobRepository _jobs = PrintJobRepository();

  /// Set once the launch sync has run, so reopening a screen does not hammer
  /// the printer.
  static bool _launchSyncDone = false;

  @visibleForTesting
  static void resetLaunchGuard() => _launchSyncDone = false;

  Future<SyncOutcome> sync(Printer printer) async {
    final id = printer.id;
    if (id == null) {
      throw const MoonrakerException('Save the printer before syncing it.');
    }
    final address = printer.moonrakerUrl?.trim() ?? '';
    if (address.isEmpty) {
      throw const MoonrakerException(
        'This printer has no Moonraker address yet. Connect it first.',
      );
    }

    final client = await _connect(address, printer.moonrakerApiKey);
    final totals = await client.totals();
    final jobs = await client.history(limit: 50);
    final now = DateTime.now();

    final newJobs = await _jobs.upsertAll(
      id,
      <PrintJob>[
        for (final job in jobs) job.toPrintJob(id, now),
      ],
    );

    var hours = printer.totalPrintHours;
    var moved = false;
    if (totals.hours > hours + 0.005) {
      hours = totals.hours;
      await _printers.setPrintHours(id, hours);
      moved = true;
    }

    // Remember the address that actually answered, so a printer found through
    // Fluidd's port is not probed again on every launch.
    final answered = client.base.toString();
    if (answered != address) {
      await _printers.setMoonrakerConnection(
        id,
        url: answered,
        apiKey: printer.moonrakerApiKey,
      );
    }
    await _printers.setLastSyncedAt(id, now);

    final refreshed = await _printers.byId(id) ?? printer;
    return SyncOutcome(
      printer: refreshed,
      newJobs: newJobs,
      odometerMoved: moved,
      hours: hours,
      jobCount: await _jobs.countForPrinter(id),
    );
  }

  /// Syncs every printer that has an address, skipping the ones that fail.
  /// Returns how many answered.
  Future<int> syncAll() async {
    final printers = await _printers.all();
    var synced = 0;
    for (final printer in printers) {
      if ((printer.moonrakerUrl ?? '').trim().isEmpty) continue;
      try {
        await sync(printer);
        synced++;
      } catch (error) {
        debugPrint('Moonraker: could not sync ${printer.name} ($error)');
      }
    }
    return synced;
  }

  /// The quiet sync the dashboard runs when the app opens. Runs once per
  /// launch; errors are logged, never shown, so an offline printer cannot turn
  /// the dashboard into an error screen.
  Future<int> syncOnLaunch() async {
    if (_launchSyncDone) return 0;
    _launchSyncDone = true;
    return syncAll();
  }

  /// Forgets the connection and everything mirrored from it. Maintenance logs
  /// are untouched.
  Future<void> disconnect(Printer printer) async {
    final id = printer.id;
    if (id == null) return;
    await _printers.setMoonrakerConnection(id, url: null, apiKey: null);
    await _printers.setLastSyncedAt(id, null);
    await _jobs.clearForPrinter(id);
  }
}
