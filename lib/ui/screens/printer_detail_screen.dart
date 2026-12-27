import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../services/due_status.dart';
import '../../services/home_widget.dart';
import '../../services/moonraker.dart';
import '../../services/printer_sync.dart';
import '../mac_controls.dart';
import '../macos_theme.dart';
import '../routes.dart';
import '../sync_prompt.dart';
import '../task_definition_dialog.dart';
import '../widgets.dart';
import 'add_log_entry_screen.dart';
import 'edit_printer_screen.dart';

/// Marks the compact header the sidebar pane draws, so its height — and so the
/// height it hands back to the task list — can be checked.
const Key macPaneHeaderKey = ValueKey<String>('macPaneHeader');

class PrinterDetailScreen extends StatefulWidget {
  const PrinterDetailScreen({
    super.key,
    required this.printerId,
    this.embedded = false,
    this.onDeleted,
    this.onChanged,
  });

  final int printerId;

  /// Render as a plain pane instead of a pushed route: no [Scaffold] or
  /// `AppBar`, and the printer's own actions move into a header row. Used by
  /// the macOS sidebar shell, where the detail lives beside the printer list.
  final bool embedded;

  /// Called instead of popping when an embedded detail deletes its printer.
  final VoidCallback? onDeleted;

  /// Called after an embedded detail changes the printer, so the surrounding
  /// shell can refresh the names it is showing.
  final VoidCallback? onChanged;

  @override
  State<PrinterDetailScreen> createState() => _PrinterDetailScreenState();
}

class _PrinterDetailScreenState extends State<PrinterDetailScreen> {
  final _printers = PrinterRepository();
  final _tasks = TaskRepository();
  final _logs = LogRepository();
  final _nozzleRepo = NozzleRepository();
  final _jobs = PrintJobRepository();
  final _sync = PrinterSyncService();

  Printer? _printer;
  List<PrinterTask> _schedules = const <PrinterTask>[];
  List<LogEntry> _entries = const <LogEntry>[];
  List<Nozzle> _nozzles = const <Nozzle>[];
  List<PrintJob> _prints = const <PrintJob>[];
  bool _syncing = false;

  /// Selection mode on the schedule tab: tick the jobs done, then mark them in
  /// one go instead of opening each card's menu.
  bool _selecting = false;
  final Set<int> _selectedSchedules = <int>{};
  bool _loading = true;
  Object? _error;

  /// Which pane the embedded header's segmented control has selected. Only the
  /// sidebar layout uses it; the pushed screen keeps a real `TabBar`.
  int _pane = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final printer = await _printers.byId(widget.printerId);
      if (printer == null) {
        if (!mounted) return;
        setState(() {
          _error = 'This printer no longer exists.';
          _loading = false;
        });
        return;
      }
      final schedules = await _tasks.schedulesFor(printer.id!);
      final entries = await _logs.forPrinter(printer.id!);
      final nozzles = await _nozzleRepo.forPrinter(printer.id!);
      final prints = await _jobs.forPrinter(printer.id!);
      if (!mounted) return;
      setState(() {
        _printer = printer;
        _schedules = schedules;
        _entries = entries;
        _nozzles = nozzles;
        _prints = prints;
        _error = null;
        _loading = false;
      });
      // Marking a task done or editing a schedule here changes the counts the
      // Android widget shows, even if the user goes straight to the home
      // screen without popping back to the dashboard.
      await HomeWidgetService.instance.refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  // -- actions ---------------------------------------------------------------

  /// Reloads this pane and tells the surrounding shell, so the sidebar's
  /// per-printer badges and the dashboard's attention list do not keep showing
  /// counts from before the change.
  Future<void> _refresh() async {
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _editPrinter() async {
    final saved = await Navigator.of(context).push<bool>(
      pushPage(
        (_) => EditPrinterScreen(printer: _printer),
        maxWidth: 720,
        maxHeight: 640,
      ),
    );
    if (saved == true) await _refresh();
  }

  Future<void> _deletePrinter() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete printer?'),
        content: Text(
          '"${_printer!.name}" and its maintenance history and schedule will be '
          'permanently deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _printers.delete(widget.printerId);
    if (!mounted) return;
    if (widget.embedded) {
      widget.onDeleted?.call();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _editHours() async {
    final printer = _printer!;
    final result = await showPrintHoursDialog(
      context,
      currentHours: printer.totalPrintHours,
    );
    if (result == null || result < 0) return;
    await _printers.setPrintHours(printer.id!, result);
    await _refresh();
  }

  /// Asks for the printer's Moonraker address, then syncs once so the user
  /// immediately sees the connection worked.
  Future<void> _connectPrinter() async {
    final printer = _printer!;
    final connection = await showDialog<_Connection>(
      context: context,
      builder: (_) => _ConnectDialog(
        initialAddress: printer.moonrakerUrl,
        initialApiKey: printer.moonrakerApiKey,
      ),
    );
    if (connection == null || !mounted) return;

    await _printers.setMoonrakerConnection(
      printer.id!,
      url: connection.url,
      apiKey: connection.apiKey,
    );
    await _load();
    if (!mounted) return;
    await _syncNow();
  }

  Future<void> _syncNow() async {
    final printer = _printer;
    if (printer == null || _syncing) return;
    setState(() => _syncing = true);
    try {
      final outcome = await _sync.sync(printer);
      await _load();
      if (!mounted) return;
      final updated = await offerBaselineUpdate(context, outcome);
      if (updated && mounted) await _refresh();
      if (!mounted) return;
      final summary = outcome.newJobs == 0
          ? 'Up to date · ${outcome.jobCount} prints on record'
          : 'Synced · ${outcome.summary}';
      showSnack(
        context,
        updated ? '$summary · hour timers updated' : summary,
      );
    } on MoonrakerException catch (error) {
      if (!mounted) return;
      showSnack(context, error.message);
    } catch (error) {
      if (!mounted) return;
      showSnack(context, 'Could not sync: $error');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _disconnectPrinter() async {
    final printer = _printer!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Disconnect from Moonraker?'),
        content: Text(
          '"${printer.name}" stays in your workshop with its maintenance '
          'history. The print jobs mirrored from it are removed, and the '
          'print-hours total stays where it is.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _sync.disconnect(printer);
    await _load();
    if (!mounted) return;
    showSnack(context, 'Disconnected from ${printer.name}');
  }

  Future<void> _addLogEntry() async {    final saved = await Navigator.of(context).push<bool>(
      pushPage(
        (_) => AddLogEntryScreen(initialPrinter: _printer),
        maxWidth: 760,
        maxHeight: 660,
      ),
    );
    if (saved == true) await _refresh();
  }

  Future<void> _assignTask() async {
    final printer = _printer!;
    final definitions = await _tasks.definitions();
    final assigned = _schedules.map((s) => s.taskId).toSet();

    // A task can live on the whole printer and again on each nozzle, so it is
    // only "used up" once every one of those slots has a schedule.
    final slots = _nozzles.length + 1;
    final available = definitions
        .where((d) => assigned.where((id) => id == d.id).length < slots)
        .toList();

    if (!mounted) return;

    final chosen = await showModalBottomSheet<MaintenanceTask>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                'Assign a task',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            // Creating a task at the moment it turns out to be missing saves
            // leaving the printer, opening the library and coming back.
            ListTile(
              leading: const Icon(Icons.add_circle_outline),
              title: const Text('New maintenance task'),
              subtitle: const Text('Add it to the library and assign it now'),
              onTap: () async {
                final created = await showDialog<MaintenanceTask>(
                  context: context,
                  builder: (_) => const TaskDefinitionDialog(),
                );
                if (created != null && context.mounted) {
                  Navigator.of(context).pop(created);
                }
              },
            ),
            const Divider(height: 1),
            if (available.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  'Every task in the library is already assigned. Create one '
                  'above.',
                ),
              ),
            ..._groupByCategory(available).entries.expand(
              (group) => <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                  child: Text(
                    group.key.toUpperCase(),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          letterSpacing: 0.8,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ),
                ...group.value.map(
                  (task) => ListTile(
                    leading: const Icon(Icons.build_outlined),
                    title: Text(task.name),
                    subtitle: Text(
                      task.description ??
                          DueStatus.describeInterval(
                            hours: task.intervalHours,
                            days: task.intervalDays,
                            months: task.intervalMonths,
                          ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(context).pop(task),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;

    final taken = _schedules
        .where((s) => s.taskId == chosen.id && s.nozzleId != null)
        .map((s) => s.nozzleId!)
        .toSet();
    final wholePrinterTaken =
        _schedules.any((s) => s.taskId == chosen.id && s.nozzleId == null);

    final result = await showDialog<_ScheduleResult>(
      context: context,
      builder: (_) => _ScheduleDialog(
        heading: 'Schedule "${chosen.name}"',
        taskDescription: chosen.description,
        initialHours: chosen.intervalHours,
        initialDays: chosen.intervalDays,
        initialMonths: chosen.intervalMonths,
        printerHours: printer.totalPrintHours,
        nozzles: _nozzles,
        takenNozzleIds: taken,
        wholePrinterTaken: wholePrinterTaken,
      ),
    );
    if (result == null) return;

    final id = await _tasks.assign(
      printerId: printer.id!,
      taskId: chosen.id!,
      intervalHours: result.intervalHours,
      intervalDays: result.intervalDays,
      intervalMonths: result.intervalMonths,
      nozzleId: result.nozzleId,
    );
    if (result.lastDoneAt != null || result.lastDoneHours != null) {
      await _tasks.updateSchedule(PrinterTask(
        id: id,
        printerId: printer.id!,
        taskId: chosen.id!,
        nozzleId: result.nozzleId,
        intervalHours: result.intervalHours,
        intervalDays: result.intervalDays,
        intervalMonths: result.intervalMonths,
        lastDoneAt: result.lastDoneAt,
        lastDoneHours: result.lastDoneHours,
        enabled: true,
        taskName: chosen.name,
      ));
    }
    await _refresh();
  }

  /// Groups the picker's choices by their library category, preserving the
  /// library's own ordering. Junior tasks with no category fall under "My tasks".
  Map<String, List<MaintenanceTask>> _groupByCategory(
    List<MaintenanceTask> tasks,
  ) {
    final groups = <String, List<MaintenanceTask>>{};
    for (final task in tasks) {
      groups.putIfAbsent(task.category ?? 'My tasks', () => <MaintenanceTask>[])
          .add(task);
    }
    return groups;
  }

  Future<void> _editSchedule(PrinterTask schedule) async {
    // This schedule's own target is never a conflict with itself.
    final siblings = _schedules.where(
      (s) => s.taskId == schedule.taskId && s.id != schedule.id,
    );
    final result = await showDialog<_ScheduleResult>(
      context: context,
      builder: (_) => _ScheduleDialog(
        heading: 'Edit "${schedule.taskName}"',
        taskDescription: schedule.taskDescription,
        initialHours: schedule.intervalHours,
        initialDays: schedule.intervalDays,
        initialMonths: schedule.intervalMonths,
        initialLastDoneAt: schedule.lastDoneAt,
        initialLastDoneHours: schedule.lastDoneHours,
        initialEnabled: schedule.enabled,
        printerHours: _printer!.totalPrintHours,
        nozzles: _nozzles,
        initialNozzleId: schedule.nozzleId,
        takenNozzleIds: siblings
            .where((s) => s.nozzleId != null)
            .map((s) => s.nozzleId!)
            .toSet(),
        wholePrinterTaken: siblings.any((s) => s.nozzleId == null),
      ),
    );
    if (result == null) return;

    await _tasks.updateSchedule(PrinterTask(
      id: schedule.id,
      printerId: schedule.printerId,
      taskId: schedule.taskId,
      nozzleId: result.nozzleId,
      intervalHours: result.intervalHours,
      intervalDays: result.intervalDays,
      intervalMonths: result.intervalMonths,
      lastDoneAt: result.lastDoneAt,
      lastDoneHours: result.lastDoneHours,
      enabled: result.enabled,
      taskName: schedule.taskName,
      taskDescription: schedule.taskDescription,
    ));
    await _refresh();
  }

  /// The odometer a schedule is measured against: its own nozzle's, or the
  /// machine's for a whole-printer job.
  double _hoursFor(PrinterTask schedule) {
    final nozzleId = schedule.nozzleId;
    if (nozzleId != null) {
      for (final nozzle in _nozzles) {
        if (nozzle.id == nozzleId) return nozzle.totalPrintHours;
      }
    }
    return _printer?.totalPrintHours ?? 0;
  }

  Future<void> _snooze(PrinterTask schedule, Duration duration) async {
    await _tasks.snooze(schedule.id!, DateTime.now().add(duration));
    await _refresh();
    if (!mounted) return;
    showSnack(context, 'Snoozed "${schedule.taskName}"');
  }

  Future<void> _clearSnooze(PrinterTask schedule) async {
    await _tasks.clearSnooze(schedule.id!);
    await _refresh();
  }

  Future<void> _markDoneNow(PrinterTask schedule) async {
    final printer = _printer!;
    final now = DateTime.now();
    final hours = _hoursFor(schedule);
    await _logs.insert(LogEntry(
      printerId: printer.id!,
      printerTaskId: schedule.id,
      nozzleId: schedule.nozzleId,
      title: schedule.taskName,
      performedAt: now,
      hoursAtService: hours,
      createdAt: now,
    ));
    await _tasks.markDone(
      printerTaskId: schedule.id!,
      performedAt: now,
      hoursAtService: hours,
    );
    await _refresh();
    if (!mounted) return;
    showSnack(context, 'Logged "${schedule.taskName}"');
  }

  void _toggleSelecting() {
    setState(() {
      _selecting = !_selecting;
      _selectedSchedules.clear();
    });
  }

  void _toggleSelected(PrinterTask schedule) {
    final id = schedule.id;
    if (id == null) return;
    setState(() {
      if (!_selectedSchedules.add(id)) _selectedSchedules.remove(id);
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedSchedules.length == _schedules.length) {
        _selectedSchedules.clear();
      } else {
        _selectedSchedules
          ..clear()
          ..addAll(_schedules.map((s) => s.id).whereType<int>());
      }
    });
  }

  /// Marks every ticked task done today, one history entry and one timer reset
  /// per task, then leaves selection mode.
  Future<void> _markSelectedDone() async {
    final ids = Set<int>.of(_selectedSchedules);
    if (ids.isEmpty) return;
    final printer = _printer!;
    final now = DateTime.now();

    for (final schedule in _schedules) {
      if (schedule.id == null || !ids.contains(schedule.id)) continue;
      final hours = _hoursFor(schedule);
      await _logs.insert(LogEntry(
        printerId: printer.id!,
        printerTaskId: schedule.id,
        nozzleId: schedule.nozzleId,
        title: schedule.taskName,
        performedAt: now,
        hoursAtService: hours,
        createdAt: now,
      ));
      await _tasks.markDone(
        printerTaskId: schedule.id!,
        performedAt: now,
        hoursAtService: hours,
      );
    }

    setState(() {
      _selecting = false;
      _selectedSchedules.clear();
    });
    await _refresh();
    if (!mounted) return;
    showSnack(
      context,
      ids.length == 1
          ? 'Marked 1 task done'
          : 'Marked ${ids.length} tasks done',
    );
  }

  Future<void> _removeSchedule(PrinterTask schedule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove from schedule?'),
        content: Text(
          '"${schedule.taskName}" will no longer be tracked for this printer. '
          'History entries are kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _tasks.removeSchedule(schedule.id!);
    await _refresh();
  }

  Future<void> _deleteEntry(LogEntry entry) async {
    await _logs.delete(entry.id!);
    await _refresh();
  }

  // -- build -----------------------------------------------------------------

  int get _overdueCount => _schedules.where((s) {
        final info = DueStatus.evaluate(
          printer: _printer!,
          schedule: s,
          nozzleHours: _hoursFor(s),
        );
        return info.level == DueLevel.overdue;
      }).length;

  int get _dueSoonCount => _schedules.where((s) {
        final info = DueStatus.evaluate(
          printer: _printer!,
          schedule: s,
          nozzleHours: _hoursFor(s),
        );
        return info.level == DueLevel.dueSoon;
      }).length;

  @override
  Widget build(BuildContext context) {
    final printer = _printer;

    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (printer != null) _buildEmbeddedHeader(context, printer),
          Expanded(child: _buildBody(printer, compact: true)),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(printer?.name ?? 'Printer'),
        actions: [
          if (printer != null)
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') _editPrinter();
                if (value == 'delete') _deletePrinter();
              },
              itemBuilder: (context) => const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'edit',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text('Edit printer'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem<String>(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text('Delete printer'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
        ],
      ),
      floatingActionButton: printer == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _addLogEntry,
              icon: const Icon(Icons.add),
              label: const Text('Log maintenance'),
            ),
      body: _buildBody(printer),
    );
  }

  Widget _buildBody(Printer? printer, {bool compact = false}) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorView(error: _error!, onRetry: _load);
    if (printer == null) {
      return const EmptyState(
        icon: Icons.print_disabled_outlined,
        title: 'Not found',
        message: 'This printer is no longer in your workshop.',
      );
    }

    final schedule = _buildScheduleTab(printer);
    final history = _buildHistoryTab(printer);
    final prints = _buildPrintsTab(printer);

    // The sidebar pane spends its height on the list: the header above it
    // already carries the printer's numbers *and* the switch between panes, so
    // repeating them here would cost the list about 180px of window.
    if (compact) {
      return IndexedStack(
        index: _pane,
        children: <Widget>[schedule, history, prints],
      );
    }

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          _HeaderCard(
            printer: printer,
            overdue: _overdueCount,
            dueSoon: _dueSoonCount,
            nozzles: _nozzles,
            onEditHours: _editHours,
          ),
          const TabBar(
            tabs: <Widget>[
              Tab(text: 'Schedule'),
              Tab(text: 'History'),
              Tab(text: 'Prints'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: <Widget>[schedule, history, prints],
            ),
          ),
        ],
      ),
    );
  }

  /// The pane header used when [PrinterDetailScreen.embedded].
  ///
  /// On a Mac the sidebar is only 216px, so the printer's name, its live
  /// numbers and its actions are packed into one dense bar. The stacked header
  /// card the pushed screen uses would cost the task list roughly 180px — a
  /// quarter of the window — and it repeated the name that the sidebar is
  /// already showing.
  Widget _buildEmbeddedHeader(BuildContext context, Printer printer) {
    final theme = Theme.of(context);
    final overdue = _overdueCount;
    final dueSoon = _dueSoonCount;

    return DecoratedBox(
      key: macPaneHeaderKey,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.colorScheme.outline)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        printer.name,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (printer.subtitle.isNotEmpty)
                        Text(
                          printer.subtitle,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                MacSegmentedControl<int>(
                  showIcons: false,
                  segments: const <MacSegment<int>>[
                    MacSegment<int>(
                      value: 0,
                      label: 'Schedule',
                      icon: Icons.checklist_rtl,
                    ),
                    MacSegment<int>(
                      value: 1,
                      label: 'History',
                      icon: Icons.history,
                    ),
                    MacSegment<int>(
                      value: 2,
                      label: 'Prints',
                      icon: Icons.print_outlined,
                    ),
                  ],
                  value: _pane,
                  onChanged: (value) => setState(() => _pane = value),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _addLogEntry,
                  icon: const Icon(Icons.add, size: 14),
                  label: const Text('New Log Entry'),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Edit printer',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _editPrinter,
                ),
                IconButton(
                  tooltip: 'Delete printer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _deletePrinter,
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Everything the header card would have stacked, in one wrapping
            // strip. It reflows rather than overflowing at the window's
            // minimum width.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _StatChip(
                  icon: Icons.timer_outlined,
                  value: '${formatHours(printer.totalPrintHours)} h',
                  label: 'print hours',
                  tooltip: 'Set print hours',
                  onTap: _editHours,
                ),
                _StatChip(
                  icon: overdue > 0
                      ? Icons.error_outline
                      : Icons.check_circle_outline,
                  value: '$overdue',
                  label: 'overdue',
                  color: overdue > 0 ? theme.colorScheme.error : null,
                ),
                _StatChip(
                  icon: Icons.schedule,
                  value: '$dueSoon',
                  label: 'due soon',
                  color: dueSoon > 0 ? MacColors.orangeFor(theme.brightness) : null,
                ),
                if (_nozzles.length == 1)
                  _SetupChip(
                    icon: Icons.print_outlined,
                    parts: [
                      (
                        label: 'Nozzle',
                        value: _nozzles.first.specLabel.isEmpty
                            ? _nozzles.first.displayName
                            : _nozzles.first.specLabel,
                      ),
                    ],
                  )
                else if (_nozzles.length > 1)
                  _SetupChip(
                    icon: Icons.print_outlined,
                    parts: [(label: 'Nozzles', value: '${_nozzles.length}')],
                  ),
                if (printer.buildPlate != null)
                  _SetupChip(
                    icon: Icons.layers_outlined,
                    parts: [(label: 'Plate', value: printer.buildPlate!)],
                  ),
                // Serial and purchase date share a chip: the same lines of text,
                // but one gap and one lot of padding instead of two.
                if (printer.serialNumber != null ||
                    printer.purchaseDate != null)
                  _SetupChip(
                    icon: printer.serialNumber != null
                        ? Icons.tag
                        : Icons.shopping_bag_outlined,
                    parts: [
                      if (printer.serialNumber != null)
                        (label: 'S/N', value: printer.serialNumber!),
                      if (printer.purchaseDate != null)
                        (
                          label: 'Bought',
                          value: formatDate(printer.purchaseDate!),
                        ),
                    ],
                  ),
              ],
            ),
            if (printer.notes != null) ...[
              const SizedBox(height: 8),
              Tooltip(
                message: printer.notes!,
                child: Text(
                  printer.notes!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildScheduleTab(Printer printer) {
    // Most urgent first: whatever has burned through the largest share of its
    // interval sits at the top, so the eye lands on what needs doing. A
    // snoozed task keeps that position — it is hidden from the dashboard, not
    // from the list it has to be cleared from — so it is ranked by the wear it
    // would show without the snooze.
    final ranked = _schedules
        .map((schedule) {
          final hours = _hoursFor(schedule);
          final info = DueStatus.evaluate(
            printer: printer,
            schedule: schedule,
            nozzleHours: hours,
          );
          final rankedBy = info.level == DueLevel.snoozed
              ? DueStatus.evaluate(
                  printer: printer,
                  schedule: schedule.copyWith(clearSnoozedUntil: true),
                  nozzleHours: hours,
                )
              : info;
          return (
            schedule: schedule,
            info: info,
            progress: rankedBy.progress ?? -1,
          );
        })
        .toList()
      ..sort((a, b) => b.progress.compareTo(a.progress));

    return CustomScrollView(
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(
            child: _selecting
                ? _buildSelectionBar()
                : Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _assignTask,
                          icon: const Icon(Icons.add_task),
                          label: const Text('Assign a maintenance task'),
                        ),
                      ),
                      if (_schedules.isNotEmpty) ...<Widget>[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _toggleSelecting,
                          icon: const Icon(Icons.checklist),
                          label: const Text('Select'),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
        if (_schedules.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: Icons.checklist_rtl,
              title: 'Nothing scheduled',
              message:
                  'Assign tasks from your library to get reminded before things wear out.',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            sliver: SliverList.separated(
              itemCount: ranked.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final row = ranked[index];
                return _ScheduleCard(
                  schedule: row.schedule,
                  info: row.info,
                  selecting: _selecting,
                  selected: _selectedSchedules.contains(row.schedule.id),
                  onToggle: () => _toggleSelected(row.schedule),
                  onTap: _selecting
                      ? () => _toggleSelected(row.schedule)
                      : () => _editSchedule(row.schedule),
                  onMarkDone: () => _markDoneNow(row.schedule),
                  onRemove: () => _removeSchedule(row.schedule),
                  onSnooze: (duration) => _snooze(row.schedule, duration),
                  onClearSnooze: () => _clearSnooze(row.schedule),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildSelectionBar() {
    final theme = Theme.of(context);
    final count = _selectedSchedules.length;
    final all = _schedules.isNotEmpty && count == _schedules.length;
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            count == 0 ? 'Select tasks' : '$count selected',
            style: theme.textTheme.titleSmall,
          ),
        ),
        TextButton(
          onPressed: _toggleSelectAll,
          child: Text(all ? 'Clear' : 'Select all'),
        ),
        const SizedBox(width: 4),
        FilledButton(
          onPressed: count == 0 ? null : _markSelectedDone,
          child: const Text('Mark done'),
        ),
        IconButton(
          tooltip: 'Cancel selection',
          icon: const Icon(Icons.close),
          onPressed: _toggleSelecting,
        ),
      ],
    );
  }

  Widget _buildHistoryTab(Printer printer) {
    if (_entries.isEmpty) {
      return const EmptyState(
        icon: Icons.history,
        title: 'No history yet',
        message: 'Logged maintenance will appear here, newest first.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: _entries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final entry = _entries[index];
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            title: Text(entry.title),
            subtitle: Text(_entrySubtitle(entry)),
            isThreeLine: _entrySubtitle(entry).contains('\n'),
            trailing: IconButton(
              tooltip: 'Delete entry',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _deleteEntry(entry),
            ),
          ),
        );
      },
    );
  }

  String _entrySubtitle(LogEntry entry) {
    final lines = <String>[
      formatDate(entry.performedAt) +
          (entry.hoursAtService != null
              ? '  ·  ${formatHours(entry.hoursAtService!)} h'
              : '') +
          (entry.nozzleLabel != null ? '  ·  ${entry.nozzleLabel}' : ''),
    ];
    if (entry.partName != null) {
      lines.add(
        'Parts: ${entry.partQuantity ?? 1} × ${entry.partName}',
      );
    } else if (entry.partsUsed != null) {
      lines.add('Parts: ${entry.partsUsed}');
    }
    if (entry.cost != null) lines.add('Cost: ${formatMoney(entry.cost!)}');
    if (entry.notes != null) lines.add(entry.notes!);
    return lines.join('\n');
  }

  Widget _buildPrintsTab(Printer printer) {
    final connected = (printer.moonrakerUrl ?? '').trim().isNotEmpty;
    final header = _SyncBar(
      printer: printer,
      syncing: _syncing,
      onConnect: _connectPrinter,
      onSync: _syncNow,
      onDisconnect: connected ? _disconnectPrinter : null,
    );

    if (_prints.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: <Widget>[
          header,
          const SizedBox(height: 8),
          EmptyState(
            icon: connected ? Icons.print_outlined : Icons.lan_outlined,
            title: connected ? 'No prints yet' : 'Not connected',
            message: connected
                ? 'Print a job and sync again — the printer reports what it has '
                    'finished, and its total print time moves the odometer.'
                : 'Connect this printer to Moonraker to pull its print hours and '
                    'recent jobs automatically. Works with Klipper machines such '
                    'as the Creality K2.',
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: _prints.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index == 0) return header;
        return _PrintJobCard(job: _prints[index - 1]);
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.printer,
    required this.overdue,
    required this.dueSoon,
    required this.nozzles,
    required this.onEditHours,
  });

  final Printer printer;
  final int overdue;
  final int dueSoon;
  final List<Nozzle> nozzles;
  final VoidCallback onEditHours;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (printer.subtitle.isNotEmpty)
            Text(
              printer.subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: InkWell(
                  onTap: onEditHours,
                  borderRadius: BorderRadius.circular(14),
                  child: StatCard(
                    icon: Icons.timer_outlined,
                    value: '${formatHours(printer.totalPrintHours)} h',
                    label: 'Print hours  ·  tap to edit',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatCard(
                  icon: overdue > 0 ? Icons.error_outline : Icons.check_circle_outline,
                  value: '$overdue',
                  label: overdue > 0 ? 'Overdue' : 'Nothing overdue',
                  color: overdue > 0 ? theme.colorScheme.error : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: StatCard(
                  icon: Icons.schedule,
                  value: '$dueSoon',
                  label: 'Due soon',
                  color: dueSoon > 0 ? const Color(0xFFB26A00) : null,
                ),
              ),
            ],
          ),
          if (printer.serialNumber != null || printer.purchaseDate != null) ...[
            const SizedBox(height: 12),
            Text(
              [
                if (printer.serialNumber != null) 'S/N ${printer.serialNumber}',
                if (printer.purchaseDate != null)
                  'Purchased ${formatDate(printer.purchaseDate!)}',
              ].join('  ·  '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (printer.notes != null) ...[
            const SizedBox(height: 8),
            Text(printer.notes!, style: theme.textTheme.bodySmall),
          ],
          if (nozzles.isNotEmpty || printer.buildPlate != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                if (nozzles.isNotEmpty)
                  _SetupChip(
                    icon: Icons.local_fire_department_outlined,
                    parts: [
                      nozzles.length == 1
                          ? (
                              label: 'Nozzle',
                              value: nozzles.first.specLabel.isEmpty
                                  ? nozzles.first.displayName
                                  : nozzles.first.specLabel,
                            )
                          : (label: 'Nozzles', value: '${nozzles.length}'),
                    ],
                  ),
                if (printer.buildPlate != null)
                  _SetupChip(
                    icon: Icons.layers_outlined,
                    parts: [(label: 'Build plate', value: printer.buildPlate!)],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A small read-only chip for the header — "Nozzle: 0.4 mm brass".
///
/// Takes a list of pairs so that details belonging together share one chip:
/// "S/N: V2-0123 · Bought: Mar 14, 2024". One chip is one gap and one row of
/// padding, which is what keeps the strip from wrapping.
class _SetupChip extends StatelessWidget {
  const _SetupChip({required this.icon, required this.parts});

  final IconData icon;
  final List<({String label, String value})> parts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final emphasised = theme.textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w600,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: macChipFill(theme),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          for (final (index, part) in parts.indexed) ...<Widget>[
            if (index > 0) Text('  ·  ', style: muted),
            Text('${part.label}: ', style: muted),
            Text(part.value, style: emphasised),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Compact pane header
// ---------------------------------------------------------------------------

/// One of the printer's live numbers, in the same footprint as a [_SetupChip]
/// rather than a [StatCard].
///
/// The embedded pane header has to fit the same information into a single
/// strip, because every pixel it takes comes out of the task list below it.
class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.icon,
    required this.value,
    required this.label,
    this.color,
    this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final String value;
  final String label;

  /// Tints the whole chip when the number is worth noticing.
  final Color? color;

  final String? tooltip;

  /// Makes the chip an editing affordance, which is what the print-hours
  /// figure is for.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;

    Widget chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: macChipFill(theme),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: color ?? secondary),
          const SizedBox(width: 6),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: secondary),
          ),
        ],
      ),
    );

    if (onTap != null) {
      chip = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: chip),
      );
    }
    return Tooltip(message: tooltip ?? label, child: chip);
  }
}

// ---------------------------------------------------------------------------
// Schedule card
// ---------------------------------------------------------------------------

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.schedule,
    required this.info,
    required this.onTap,
    required this.onMarkDone,
    required this.onRemove,
    required this.onSnooze,
    required this.onClearSnooze,
    this.selecting = false,
    this.selected = false,
    this.onToggle,
  });

  final PrinterTask schedule;
  final DueInfo info;
  final VoidCallback onTap;
  final VoidCallback onMarkDone;
  final VoidCallback onRemove;
  final ValueChanged<Duration> onSnooze;
  final VoidCallback onClearSnooze;
  final bool selecting;
  final bool selected;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lastDone = schedule.lastDoneAt == null
        ? 'Never recorded'
        : 'Last done ${formatDate(schedule.lastDoneAt!)}'
            '${schedule.lastDoneHours != null ? ' at ${formatHours(schedule.lastDoneHours!)} h' : ''}';

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (selecting)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Checkbox(
                        value: selected,
                        onChanged: (_) => onToggle?.call(),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          schedule.taskName,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (schedule.nozzleLabel != null)
                          Text(
                            schedule.nozzleLabel!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        if (schedule.snoozedUntil != null &&
                            info.level == DueLevel.snoozed)
                          Text(
                            'Snoozed until ${formatDate(schedule.snoozedUntil!)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  DueBadge(info: info, compact: true),
                  if (!selecting)
                    PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'done') onMarkDone();
                      if (value == 'snooze1') {
                        onSnooze(const Duration(days: 1));
                      }
                      if (value == 'snooze3') {
                        onSnooze(const Duration(days: 3));
                      }
                      if (value == 'snooze7') {
                        onSnooze(const Duration(days: 7));
                      }
                      if (value == 'snooze30') {
                        onSnooze(const Duration(days: 30));
                      }
                      if (value == 'unsnooze') onClearSnooze();
                      if (value == 'remove') onRemove();
                    },
                    itemBuilder: (context) => <PopupMenuEntry<String>>[
                      const PopupMenuItem<String>(
                        value: 'done',
                        child: Text('Mark done now'),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem<String>(
                        value: 'snooze1',
                        child: Text('Snooze 1 day'),
                      ),
                      const PopupMenuItem<String>(
                        value: 'snooze3',
                        child: Text('Snooze 3 days'),
                      ),
                      const PopupMenuItem<String>(
                        value: 'snooze7',
                        child: Text('Snooze 1 week'),
                      ),
                      const PopupMenuItem<String>(
                        value: 'snooze30',
                        child: Text('Snooze 1 month'),
                      ),
                      if (schedule.snoozedUntil != null)
                        const PopupMenuItem<String>(
                          value: 'unsnooze',
                          child: Text('Clear snooze'),
                        ),
                      const PopupMenuDivider(),
                      const PopupMenuItem<String>(
                        value: 'remove',
                        child: Text('Remove from schedule'),
                      ),
                    ],
                  ),
                ],
              ),
              Text(
                lastDone,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              DueProgress(info: info),
              const SizedBox(height: 6),
              Text(
                'Interval: ${_intervalLabel(schedule)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _intervalLabel(PrinterTask schedule) =>
      DueStatus.describeInterval(
        hours: schedule.intervalHours,
        days: schedule.intervalDays,
        months: schedule.intervalMonths,
      );
}

// ---------------------------------------------------------------------------
// Schedule editor dialog
// ---------------------------------------------------------------------------

class _ScheduleResult {
  const _ScheduleResult({
    this.intervalHours,
    this.intervalDays,
    this.intervalMonths,
    this.lastDoneAt,
    this.lastDoneHours,
    this.enabled = true,
    this.nozzleId,
  });

  final double? intervalHours;
  final int? intervalDays;
  final int? intervalMonths;
  final DateTime? lastDoneAt;
  final double? lastDoneHours;
  final bool enabled;
  final int? nozzleId;
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({
    required this.heading,
    required this.printerHours,
    this.nozzles = const <Nozzle>[],
    this.takenNozzleIds = const <int>{},
    this.wholePrinterTaken = false,
    this.initialNozzleId,
    this.taskDescription,
    this.initialHours,
    this.initialDays,
    this.initialMonths,
    this.initialLastDoneAt,
    this.initialLastDoneHours,
    this.initialEnabled = true,
  });

  final String heading;
  final String? taskDescription;
  final double printerHours;
  final List<Nozzle> nozzles;

  /// Targets that already carry this task. They are hidden from the picker so
  /// one job cannot be scheduled twice on the same nozzle.
  final Set<int> takenNozzleIds;
  final bool wholePrinterTaken;
  final int? initialNozzleId;
  final double? initialHours;
  final int? initialDays;
  final int? initialMonths;
  final DateTime? initialLastDoneAt;
  final double? initialLastDoneHours;
  final bool initialEnabled;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hours;
  late final TextEditingController _days;
  late final TextEditingController _months;
  late final TextEditingController _lastHours;

  DateTime? _lastDoneAt;
  bool _enabled = true;

  /// 0 means the whole printer; otherwise a nozzle id.
  int _nozzleTarget = 0;

  /// The odometer the hours field is measured against.
  double get _currentHours {
    if (_nozzleTarget != 0) {
      for (final nozzle in widget.nozzles) {
        if (nozzle.id == _nozzleTarget) return nozzle.totalPrintHours;
      }
    }
    return widget.printerHours;
  }

  @override
  void initState() {
    super.initState();
    _nozzleTarget = widget.initialNozzleId ?? 0;
    _hours = TextEditingController(
      text: widget.initialHours == null ? '' : formatHours(widget.initialHours!),
    );
    _days = TextEditingController(
      text: widget.initialDays == null ? '' : '${widget.initialDays}',
    );
    _months = TextEditingController(
      text: widget.initialMonths == null ? '' : '${widget.initialMonths}',
    );
    _lastHours = TextEditingController(
      text: widget.initialLastDoneHours == null
          ? ''
          : formatHours(widget.initialLastDoneHours!),
    );
    _lastDoneAt = widget.initialLastDoneAt;
    _enabled = widget.initialEnabled;
  }

  @override
  void dispose() {
    _hours.dispose();
    _days.dispose();
    _months.dispose();
    _lastHours.dispose();
    super.dispose();
  }

  Future<void> _pickLastDone() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _lastDoneAt ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: now,
    );
    if (picked != null) setState(() => _lastDoneAt = picked);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(_ScheduleResult(
      intervalHours: double.tryParse(_hours.text.trim().replaceAll(',', '.')),
      intervalDays: int.tryParse(_days.text.trim()),
      intervalMonths: int.tryParse(_months.text.trim()),
      lastDoneAt: _lastDoneAt,
      lastDoneHours: double.tryParse(_lastHours.text.trim().replaceAll(',', '.')),
      enabled: _enabled,
      nozzleId: _nozzleTarget == 0 ? null : _nozzleTarget,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(widget.heading),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (widget.taskDescription != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    widget.taskDescription!,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              if (widget.nozzles.length > 1) ...<Widget>[
                DropdownButtonFormField<int>(
                  initialValue: _nozzleTarget,
                  decoration: const InputDecoration(
                    labelText: 'Applies to',
                    border: OutlineInputBorder(),
                  ),
                  items: <DropdownMenuItem<int>>[
                    if (!widget.wholePrinterTaken || _nozzleTarget == 0)
                      const DropdownMenuItem<int>(
                        value: 0,
                        child: Text('Whole printer'),
                      ),
                    for (final nozzle in widget.nozzles)
                      if (!widget.takenNozzleIds.contains(nozzle.id) ||
                          nozzle.id == _nozzleTarget)
                        DropdownMenuItem<int>(
                          value: nozzle.id,
                          child: Text(nozzle.displayName),
                        ),
                  ],
                  onChanged: (value) {
                    setState(() => _nozzleTarget = value ?? 0);
                  },
                ),
                const SizedBox(height: 12),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Remind me every', style: theme.textTheme.labelLarge),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextFormField(
                      controller: _hours,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Hours',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _days,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Days',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _months,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Months',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Set any combination — whichever limit is reached first '
                  'triggers the reminder.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const Divider(height: 28),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Last performed', style: theme.textTheme.labelLarge),
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: _pickLastDone,
                borderRadius: BorderRadius.circular(4),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                  child: Text(
                    _lastDoneAt == null ? 'Not set' : formatDate(_lastDoneAt!),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _lastHours,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Print hours at that time',
                  helperText:
                      'Printer now reads ${formatHours(_currentHours)} h',
                  suffixText: 'h',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _enabled,
                onChanged: (value) => setState(() => _enabled = value),
                title: const Text('Track this task'),
                subtitle: const Text('Turn off to hide it from reminders.'),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Moonraker
// ---------------------------------------------------------------------------

/// The strip above the print list: the connection, when it last ran, and the
/// two actions that matter (sync now, disconnect).
class _SyncBar extends StatelessWidget {
  const _SyncBar({
    required this.printer,
    required this.syncing,
    required this.onConnect,
    required this.onSync,
    this.onDisconnect,
  });

  final Printer printer;
  final bool syncing;
  final VoidCallback onConnect;
  final VoidCallback onSync;
  final VoidCallback? onDisconnect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = (printer.moonrakerUrl ?? '').trim();

    if (url.isEmpty) {
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: <Widget>[
              Icon(Icons.lan_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Connect to Moonraker',
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      'Pull print hours and recent jobs from a Klipper printer.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: onConnect, child: const Text('Connect')),
            ],
          ),
        ),
      );
    }

    final host = Uri.tryParse(url)?.host ?? url;
    final last = printer.lastSyncedAt;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: <Widget>[
            Icon(Icons.lan, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(host, style: theme.textTheme.titleSmall),
                  Text(
                    last == null
                        ? 'Not synced yet'
                        : 'Synced ${formatDateTime(last)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (syncing)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              TextButton(onPressed: onSync, child: const Text('Sync now')),
            if (onDisconnect != null)
              PopupMenuButton<String>(
                tooltip: 'Printer connection',
                onSelected: (value) {
                  if (value == 'connect') onConnect();
                  if (value == 'disconnect') onDisconnect!();
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(
                    value: 'connect',
                    child: Text('Change address'),
                  ),
                  const PopupMenuItem<String>(
                    value: 'disconnect',
                    child: Text('Disconnect'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _PrintJobCard extends StatelessWidget {
  const _PrintJobCard({required this.job});

  final PrintJob job;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = job.status.toLowerCase();

    final IconData icon;
    Color? color;
    if (status == 'completed') {
      icon = Icons.check_circle_outline;
      color = theme.colorScheme.primary;
    } else if (status == 'cancelled') {
      icon = Icons.cancel_outlined;
      color = theme.colorScheme.error;
    } else if (status == 'error') {
      icon = Icons.error_outline;
      color = theme.colorScheme.error;
    } else {
      icon = Icons.print_outlined;
      color = theme.colorScheme.onSurfaceVariant;
    }

    final when = job.endedAt ?? job.startedAt;
    final filament = formatFilament(job.filamentUsed);
    final details = <String>[
      if (when != null) formatDateTime(when),
      formatPrintDuration(job.printDuration),
      if (filament.isNotEmpty) filament,
    ].join('  ·  ');

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          job.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(details),
        trailing: status == 'completed'
            ? null
            : Text(
                job.status,
                style: theme.textTheme.labelSmall?.copyWith(color: color),
              ),
      ),
    );
  }
}

/// What the connect sheet hands back: the address that answered, and the key
/// to keep using with it.
class _Connection {
  const _Connection({required this.url, this.apiKey});

  final String url;
  final String? apiKey;
}

/// Asks for the printer's address and proves it works before saving it.
class _ConnectDialog extends StatefulWidget {
  const _ConnectDialog({this.initialAddress, this.initialApiKey});

  final String? initialAddress;
  final String? initialApiKey;

  @override
  State<_ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<_ConnectDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _address;
  late final TextEditingController _apiKey;

  bool _busy = false;
  String? _error;
  String? _resolved;
  String? _summary;

  @override
  void initState() {
    super.initState();
    _address = TextEditingController(text: widget.initialAddress ?? '');
    _apiKey = TextEditingController(text: widget.initialApiKey ?? '');
  }

  @override
  void dispose() {
    _address.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _summary = null;
      _resolved = null;
    });
    try {
      final key = _apiKey.text.trim();
      final client = await MoonrakerClient.connect(
        _address.text.trim(),
        apiKey: key.isEmpty ? null : key,
      );
      final info = await client.info();
      final printer = await client.printerInfo();
      if (!mounted) return;
      setState(() {
        _resolved = client.base.toString();
        _summary = '${printer.hostname}  ·  Klipper ${printer.klipperVersion}  ·  '
            '${info.ready ? 'ready' : info.klippyState}';
      });
    } on MoonrakerException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not reach the printer ($error).');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changed() {
    if (_resolved != null || _error != null) {
      setState(() {
        _resolved = null;
        _error = null;
        _summary = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Connect to Moonraker'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TextFormField(
                controller: _address,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Printer address',
                  hintText: 'e.g. 192.168.1.50',
                  helperText:
                      'Its IP address, or the Fluidd address. Port 7125 is '
                      'tried first, then 4408.',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _changed(),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return 'Enter the printer address';
                  if (MoonrakerClient.addressCandidates(text).isEmpty) {
                    return 'Try something like 192.168.1.50';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _apiKey,
                decoration: const InputDecoration(
                  labelText: 'API key (optional)',
                  helperText:
                      'Only if Moonraker asks for one — leave empty on a normal '
                      'home network.',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) => _changed(),
              ),
              const SizedBox(height: 12),
              if (_summary != null)
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.check_circle_outline,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(_summary!, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _busy ? null : _test,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Test connection'),
        ),
        FilledButton(
          onPressed: _resolved == null
              ? null
              : () {
                  final key = _apiKey.text.trim();
                  Navigator.of(context).pop(
                    _Connection(
                      url: _resolved!,
                      apiKey: key.isEmpty ? null : key,
                    ),
                  );
                },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
