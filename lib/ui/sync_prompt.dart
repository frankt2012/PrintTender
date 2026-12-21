import 'package:flutter/material.dart';

import '../services/device_settings.dart';
import '../services/printer_sync.dart';

/// After a sync, offers to move the last-done hour reading of hour-based tasks
/// that were marked done before a first sync found the printer's real odometer.
///
/// Accepting updates those tasks in place (their dates and intervals stay) and
/// returns true, so the caller can reload and drop the misleading wear.
Future<bool> offerBaselineUpdate(BuildContext context, SyncOutcome outcome) async {
  final stale = outcome.staleBaselines;
  if (stale.isEmpty) return false;
  final hours = outcome.hours.toStringAsFixed(1);
  final count = stale.length;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Update hour timers?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'The printer reports $hours h of total print time, but '
              '${count == 1 ? 'this task was' : 'these $count tasks were'} '
              'marked done while the app still had a lower reading:',
            ),
            const SizedBox(height: 12),
            for (final schedule in stale)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• ${schedule.taskName}'),
              ),
            const SizedBox(height: 12),
            Text(
              'Move ${count == 1 ? 'its' : 'their'} last-done reading up to '
              '$hours h so the hour timers start fresh from now? Dates and '
              'intervals are not changed.',
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Update'),
        ),
      ],
    ),
  );
  final printerId = outcome.printer.id;
  if (printerId != null && confirmed != null) {
    await DeviceSettings.markBaselineOfferSeen(printerId);
  }
  if (confirmed != true) return false;
  await PrinterSyncService().applyBaselineHours(stale, outcome.hours);
  return true;
}
