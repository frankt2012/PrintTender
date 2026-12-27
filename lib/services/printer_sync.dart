import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/repositories.dart';
import 'device_settings.dart';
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
    this.staleBaselines = const <PrinterTask>[],
    this.archivedJobs = 0,
  });

  /// The printer as it stands after the sync.
  final Printer printer;
  final int newJobs;

  /// Whether the machine's own total was higher than the one we had.
  final bool odometerMoved;
  final double hours;

  /// Total jobs stored for this printer, not just the new ones.
  final int jobCount;

  /// Hour-based tasks marked done recently at a lower reading than the printer
  /// now reports — typically before the first sync found its real odometer.
  /// Offered to the user so those baselines can be moved up to [hours].
  final List<PrinterTask> staleBaselines;

  /// Older mirrored jobs preserved under an archived id because Moonraker
  /// reused their job ids after a factory reset or history clear.
  final int archivedJobs;

  String get summary {
    final parts = <String>[
      if (newJobs == 1) '1 new print' else '$newJobs new prints',
      if (odometerMoved) 'odometer now ${hours.toStringAsFixed(1)} h',
      if (archivedJobs > 0) 'older prints kept after a printer reset',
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
  final TaskRepository _tasks = TaskRepository();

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

    final upsert = await _jobs.upsertAll(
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

    // Hour-based tasks marked done at a reading far below the printer's own
    // total (most often: before the first sync found the real odometer) now
    // look like they have hours on the clock. Offer once per printer to move
    // those baselines up; accepting or declining sets the marker so a declined
    // offer cannot nag on every launch.
    final staleBaselines = <PrinterTask>[];
    if (!await DeviceSettings.baselineOfferSeen(id)) {
      for (final schedule in await _tasks.schedulesFor(id)) {
        if (schedule.intervalHours == null) continue;
        final lastHours = schedule.lastDoneHours;
        final lastAt = schedule.lastDoneAt;
        if (lastHours == null || lastAt == null) continue;
        if (hours - lastHours <= 0.5) continue;
        final age = now.difference(lastAt);
        if (age.isNegative || age > const Duration(days: 7)) continue;
        staleBaselines.add(schedule);
      }
    }

    final refreshed = await _printers.byId(id) ?? printer;
    return SyncOutcome(
      printer: refreshed,
      newJobs: upsert.newJobs,
      odometerMoved: moved,
      hours: hours,
      jobCount: await _jobs.countForPrinter(id),
      staleBaselines: staleBaselines,
      archivedJobs: upsert.archivedJobs,
    );
  }

  /// Moves the last-done hours of [schedules] up to [hours], which is what
  /// the offer after a sync does when accepted. Dates and intervals stay as
  /// they are.
  Future<void> applyBaselineHours(
    List<PrinterTask> schedules,
    double hours,
  ) async {
    for (final schedule in schedules) {
      if (schedule.id == null) continue;
      await _tasks.updateSchedule(schedule.copyWith(lastDoneHours: hours));
    }
  }

  /// Syncs every printer that has an address, skipping the ones that fail.
  /// Returns the outcomes of the printers that answered.
  Future<List<SyncOutcome>> syncAll() async {
    final printers = await _printers.all();
    final outcomes = <SyncOutcome>[];
    for (final printer in printers) {
      if ((printer.moonrakerUrl ?? '').trim().isEmpty) continue;
      try {
        outcomes.add(await sync(printer));
      } catch (error) {
        debugPrint('Moonraker: could not sync ${printer.name} ($error)');
      }
    }
    return outcomes;
  }

  /// The quiet sync the dashboard runs when the app opens. Runs once per
  /// launch; errors are logged, never shown, so an offline printer cannot turn
  /// the dashboard into an error screen.
  Future<List<SyncOutcome>> syncOnLaunch() async {
    if (_launchSyncDone) return const <SyncOutcome>[];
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
