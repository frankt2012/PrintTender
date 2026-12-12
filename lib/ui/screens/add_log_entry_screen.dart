import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../mac_controls.dart';
import '../macos_theme.dart';
import '../widgets.dart';

/// Records a maintenance job. Optionally pre-filled with a printer and one of
/// its scheduled tasks. Returns `true` from [Navigator.pop] when something was
/// logged.
class AddLogEntryScreen extends StatefulWidget {
  const AddLogEntryScreen({super.key, this.initialPrinter, this.initialSchedule});

  final Printer? initialPrinter;
  final PrinterTask? initialSchedule;

  @override
  State<AddLogEntryScreen> createState() => _AddLogEntryScreenState();
}

class _AddLogEntryScreenState extends State<AddLogEntryScreen> {
  static const int _adHocValue = -1;

  final _formKey = GlobalKey<FormState>();
  final _printers = PrinterRepository();
  final _tasks = TaskRepository();
  final _logs = LogRepository();
  final _nozzleRepo = NozzleRepository();
  final _partRepo = PartRepository();

  final _title = TextEditingController();
  final _hours = TextEditingController();
  final _parts = TextEditingController();
  final _cost = TextEditingController();
  final _notes = TextEditingController();
  final _partQuantity = TextEditingController(text: '1');

  List<Printer> _printerOptions = const <Printer>[];
  List<Part> _partOptions = const <Part>[];

  /// 0 means "none picked": the free-text field is the only record.
  int _selectedPartId = 0;
  List<PrinterTask> _scheduleOptions = const <PrinterTask>[];
  List<Nozzle> _nozzleOptions = const <Nozzle>[];

  /// Dropdowns are keyed by id rather than by model object, because [Printer]
  /// has no value equality and an instance arriving from another screen would
  /// never match the freshly-loaded options.
  int? _selectedPrinterId;

  int _selectedTaskValue = _adHocValue;
  DateTime _performedAt = DateTime.now();

  /// Which toolhead a one-off job belongs to; 0 means the whole printer. A
  /// scheduled task carries its own nozzle instead.
  int _nozzleTarget = 0;

  bool _loading = true;
  bool _saving = false;

  static Printer? _find(List<Printer> printers, int? id) {
    for (final printer in printers) {
      if (printer.id == id) return printer;
    }
    return null;
  }

  Printer? get _printer => _find(_printerOptions, _selectedPrinterId);

  /// Whether a print-hour reading is meaningful for the current selection: an
  /// ad-hoc job just records where the odometer stood, and an hour-scheduled
  /// task needs it as a baseline. A day- or month-only task has no use for it.
  bool get _showHours {
    final schedule = _selectedSchedule;
    return schedule == null || schedule.intervalHours != null;
  }

  /// Seeds the hours field with the current reading of whatever this job is
  /// measured against — the nozzle's own odometer, or the machine's.
  void _prefillHours({int? nozzleId}) {
    if (_printer == null) {
      _hours.text = '';
      return;
    }
    _hours.text = formatHours(_odometerFor(nozzleId));
  }

  /// The nozzle a one-off job is being recorded against, if any.
  Nozzle? _nozzleById(int? id) {
    if (id == null) return null;
    for (final nozzle in _nozzleOptions) {
      if (nozzle.id == id) return nozzle;
    }
    return null;
  }

  double _odometerFor(int? nozzleId) {
    return _nozzleById(nozzleId)?.totalPrintHours ??
        _printer?.totalPrintHours ??
        0;
  }

  /// The nozzle this entry belongs to: the schedule's, or the one picked for a
  /// one-off job.
  int? get _effectiveNozzleId {
    final schedule = _selectedSchedule;
    if (schedule != null) return schedule.nozzleId;
    return _nozzleTarget == 0 ? null : _nozzleTarget;
  }

  Nozzle? get _effectiveNozzle => _nozzleById(_effectiveNozzleId);

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _title.dispose();
    _hours.dispose();
    _parts.dispose();
    _partQuantity.dispose();
    _cost.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final printers = await _printers.all();

    int? printerId = widget.initialPrinter?.id ??
        widget.initialSchedule?.printerId;
    if (printerId == null || !printers.any((p) => p.id == printerId)) {
      printerId = printers.isEmpty ? null : printers.first.id;
    }

    var schedules = const <PrinterTask>[];
    var nozzles = const <Nozzle>[];
    if (printerId != null) {
      schedules = await _tasks.schedulesFor(printerId);
      nozzles = await _nozzleRepo.forPrinter(printerId);
    }

    final parts = await _partRepo.all();

    final preselected = widget.initialSchedule;
    final matchIndex = preselected == null
        ? -1
        : schedules.indexWhere((s) => s.id == preselected.id);

    if (!mounted) return;
    setState(() {
      _printerOptions = printers;
      _selectedPrinterId = printerId;
      _scheduleOptions = schedules;
      _nozzleOptions = nozzles;
      _partOptions = parts;
      final nozzleId =
          matchIndex >= 0 ? schedules[matchIndex].nozzleId : null;
      _nozzleTarget = nozzleId ?? 0;
      _prefillHours(nozzleId: nozzleId);
      if (matchIndex >= 0) {
        _selectedTaskValue = schedules[matchIndex].id!;
        _title.text = schedules[matchIndex].taskName;
      }
      _loading = false;
    });
  }

  Future<void> _onPrinterChanged(int? printerId) async {
    if (printerId == null) return;
    setState(() {
      _selectedPrinterId = printerId;
      _selectedTaskValue = _adHocValue;
      _scheduleOptions = const <PrinterTask>[];
      _nozzleOptions = const <Nozzle>[];
      _nozzleTarget = 0;
      _prefillHours();
      _loading = true;
    });
    final schedules = await _tasks.schedulesFor(printerId);
    final nozzles = await _nozzleRepo.forPrinter(printerId);
    if (!mounted) return;
    setState(() {
      _scheduleOptions = schedules;
      _nozzleOptions = nozzles;
      _loading = false;
    });
  }

  void _onTaskChanged(int? value) {
    if (value == null) return;
    final match = _scheduleOptions.where((s) => s.id == value).toList();
    final schedule = match.isEmpty ? null : match.first;
    setState(() {
      _selectedTaskValue = value;
      _title.text = schedule?.taskName ?? '';
      _nozzleTarget = schedule?.nozzleId ?? 0;
      _prefillHours(nozzleId: schedule?.nozzleId);
    });
  }

  void _onNozzleTargetChanged(int? value) {
    setState(() {
      _nozzleTarget = value ?? 0;
      _prefillHours(nozzleId: _nozzleTarget == 0 ? null : _nozzleTarget);
    });
  }

  PrinterTask? get _selectedSchedule {
    if (_selectedTaskValue == _adHocValue) return null;
    for (final schedule in _scheduleOptions) {
      if (schedule.id == _selectedTaskValue) return schedule;
    }
    return null;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _performedAt,
      firstDate: DateTime(now.year - 10),
      lastDate: now,
    );
    if (picked != null) setState(() => _performedAt = picked);
  }

  double? get _hoursValue {
    final raw = _hours.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    return double.tryParse(raw);
  }

  Part? get _selectedPart {
    for (final part in _partOptions) {
      if (part.id == _selectedPartId) return part;
    }
    return null;
  }

  /// The free-text column keeps a record even when the part is deleted later:
  /// "2 × Brass nozzle 0.4", unless the user typed their own wording.
  String _partsUsedText(Part? part, int? quantity) {
    final typed = _parts.text.trim();
    if (typed.isNotEmpty) return typed;
    if (part == null) return '';
    return '${quantity ?? 1} × ${part.name}';
  }

  Future<void> _save() async {
    final printer = _printer;
    if (printer == null) {
      showSnack(context, 'Add a printer first.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final schedule = _selectedSchedule;
    final nozzleId = _effectiveNozzleId;
    final hours = _hoursValue;
    final cost = double.tryParse(_cost.text.trim().replaceAll(',', '.'));
    final part = _selectedPart;
    final partQuantity =
        part == null ? null : (int.tryParse(_partQuantity.text.trim()) ?? 1);

    setState(() => _saving = true);
    try {
      await _logs.insert(LogEntry(
        printerId: printer.id!,
        printerTaskId: schedule?.id,
        nozzleId: nozzleId,
        partId: part?.id,
        partQuantity: partQuantity,
        title: schedule?.taskName ?? _title.text.trim(),
        performedAt: _performedAt,
        hoursAtService: hours,
        partsUsed: _partsUsedText(part, partQuantity),
        cost: cost,
        notes: _notes.text.trim(),
        createdAt: DateTime.now(),
      ));

      if (schedule?.id != null) {
        await _tasks.markDone(
          printerTaskId: schedule!.id!,
          performedAt: _performedAt,
          hoursAtService: hours ?? schedule.lastDoneHours,
        );
      }

      // A logged reading is the odometer it was taken from: move that forward
      // to match, never backwards. A nozzle job reads the nozzle's hours, so it
      // leaves the machine total alone.
      final nozzle = _nozzleById(nozzleId);
      if (hours != null && nozzle != null && hours > nozzle.totalPrintHours) {
        await _nozzleRepo.update(nozzle.copyWith(totalPrintHours: hours));
      } else if (hours != null &&
          nozzleId == null &&
          hours > printer.totalPrintHours) {
        await _printers.setPrintHours(printer.id!, hours);
      }

      // The shelf follows the log: taking stock off is part of recording the
      // job, not a separate chore.
      if (part != null && part.id != null) {
        await _partRepo.consume(part.id!, partQuantity ?? 1);
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'Could not save log entry: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        body: const Center(child: CircularProgressIndicator()),
        bottomNavigationBar: isMacOS
            ? MacSheetButtonBar(
                onCancel: () => Navigator.of(context).pop(),
              )
            : null,
      );
    }
    if (_printerOptions.isEmpty) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Log maintenance'),
          automaticallyImplyLeading: !isMacOS,
        ),
        bottomNavigationBar: isMacOS
            ? MacSheetButtonBar(
                onCancel: () => Navigator.of(context).pop(),
              )
            : null,
        body: const EmptyState(
          icon: Icons.print_disabled_outlined,
          title: 'No printers',
          message: 'Add a printer before logging maintenance.',
        ),
      );
    }

    final printer = _printer;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Log maintenance'),
        automaticallyImplyLeading: !isMacOS,
      ),
      bottomNavigationBar: isMacOS
          ? MacSheetButtonBar(
              onCancel: () => Navigator.of(context).pop(),
              onDone: _save,
              doneLabel: 'Save Entry',
              busy: _saving,
            )
          : null,
      body: Form(
        key: _formKey,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, isMacOS ? 16 : 96),
          children: [
            DropdownButtonFormField<int>(
              initialValue: _selectedPrinterId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Printer',
                border: OutlineInputBorder(),
              ),
              items: _printerOptions
                  .map((p) => DropdownMenuItem<int>(
                        value: p.id,
                        child: Text(
                          p.subtitle.isEmpty
                              ? p.name
                              : '${p.name}  ·  ${p.subtitle}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ))
                  .toList(),
              onChanged: _saving ? null : _onPrinterChanged,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: _selectedTaskValue,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Task',
                helperText:
                    'Pick a scheduled task to reset its timer, or log a one-off job.',
                border: OutlineInputBorder(),
              ),
              items: <DropdownMenuItem<int>>[
                const DropdownMenuItem<int>(
                  value: _adHocValue,
                  child: Text('One-off / other'),
                ),
                ..._scheduleOptions.map(
                  (s) => DropdownMenuItem<int>(
                    value: s.id,
                    child: Text(
                      s.nozzleLabel == null
                          ? s.taskName
                          : '${s.taskName}  ·  ${s.nozzleLabel}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: _saving ? null : _onTaskChanged,
            ),
            if (_selectedSchedule == null && _nozzleOptions.length > 1) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: _nozzleTarget,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Applies to',
                  helperText: 'Which toolhead wore for this job.',
                  border: OutlineInputBorder(),
                ),
                items: <DropdownMenuItem<int>>[
                  const DropdownMenuItem<int>(
                    value: 0,
                    child: Text('Whole printer'),
                  ),
                  for (final nozzle in _nozzleOptions)
                    DropdownMenuItem<int>(
                      value: nozzle.id,
                      child: Text(nozzle.displayName),
                    ),
                ],
                onChanged: _saving ? null : _onNozzleTargetChanged,
              ),
            ],
            if (_selectedSchedule == null) ...[
              const SizedBox(height: 16),
              TextFormField(
                controller: _title,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'What did you do?',
                  hintText: 'e.g. Replaced thermistor',
                  border: OutlineInputBorder(),
                ),
                validator: (value) =>
                    (value == null || value.trim().isEmpty) ? 'Describe the job' : null,
              ),
            ] else if (_selectedSchedule!.taskDescription != null) ...[
              const SizedBox(height: 12),
              Text(
                _selectedSchedule!.taskDescription!,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            InkWell(
              onTap: _saving ? null : _pickDate,
              borderRadius: BorderRadius.circular(4),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Date performed',
                  border: OutlineInputBorder(),
                  suffixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(formatDate(_performedAt)),
              ),
            ),
            const SizedBox(height: 16),
            if (_showHours)
              TextFormField(
                controller: _hours,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: _effectiveNozzle == null
                      ? 'Print hours at service'
                      : 'Nozzle hours at service',
                  helperText: printer == null
                      ? null
                      : '${_effectiveNozzle?.displayName ?? 'Printer'} currently '
                          'reads ${formatHours(_odometerFor(_effectiveNozzleId))} h',
                  suffixText: 'h',
                  border: const OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return null;
                  final parsed =
                      double.tryParse(value.trim().replaceAll(',', '.'));
                  if (parsed == null) return 'Enter a number';
                  if (parsed < 0) return 'Cannot be negative';
                  return null;
                },
              )
            else
              Text(
                'This task is scheduled by calendar only, so print hours are '
                'not needed.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _parts,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Parts used',
                hintText: 'e.g. 0.4 mm brass nozzle',
                border: OutlineInputBorder(),
              ),
            ),
            if (_partOptions.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _selectedPartId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Take from stock',
                        helperText: 'Optional — it comes off the shelf',
                        border: OutlineInputBorder(),
                      ),
                      items: <DropdownMenuItem<int>>[
                        const DropdownMenuItem<int>(
                          value: 0,
                          child: Text('Nothing from stock'),
                        ),
                        for (final part in _partOptions)
                          DropdownMenuItem<int>(
                            value: part.id,
                            child: Text(
                              '${part.name}  ·  ${part.stockLabel}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                                _selectedPartId = value ?? 0;
                                _partQuantity.text = '1';
                              }),
                    ),
                  ),
                  if (_selectedPart != null) ...<Widget>[
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 110,
                      child: TextFormField(
                        controller: _partQuantity,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'How many',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final quantity =
                              int.tryParse(value?.trim() ?? '') ?? 0;
                          if (quantity < 1) return 'At least 1';
                          final part = _selectedPart;
                          if (part != null && quantity > part.quantity) {
                            return 'Only ${part.quantity} left';
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _cost,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Cost',
                prefixText: r'$ ',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) return null;
                final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
                if (parsed == null) return 'Enter a number';
                if (parsed < 0) return 'Cannot be negative';
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Notes',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            if (!isMacOS) FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: const Text('Save entry'),
            ),
          ],
        ),
      ),
    );
  }
}
