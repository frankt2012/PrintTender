import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../../data/task_library.dart';
import '../mac_controls.dart';
import '../macos_theme.dart';
import '../widgets.dart';

/// Create or edit a printer. Returns `true` from [Navigator.pop] on save.
class EditPrinterScreen extends StatefulWidget {
  const EditPrinterScreen({super.key, this.printer});

  final Printer? printer;

  @override
  State<EditPrinterScreen> createState() => _EditPrinterScreenState();
}

class _EditPrinterScreenState extends State<EditPrinterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _repository = PrinterRepository();
  final _tasks = TaskRepository();

  late final TextEditingController _name;
  late final TextEditingController _manufacturer;
  late final TextEditingController _model;
  late final TextEditingController _serial;
  late final TextEditingController _hours;
  late final TextEditingController _notes;

  /// Null until the existing nozzles have been read, so the form cannot save
  /// (and delete) a printer's nozzles before they are loaded.
  List<_NozzleDraft>? _nozzles;

  DateTime? _purchaseDate;
  String? _buildPlate;

  /// New printers only: assign the eight essentials with the clock starting now.
  bool _seedDefaults = true;
  bool _saving = false;

  bool get _isEditing => widget.printer?.id != null;

  @override
  void initState() {
    super.initState();
    final printer = widget.printer;
    _name = TextEditingController(text: printer?.name ?? '');
    _manufacturer = TextEditingController(text: printer?.manufacturer ?? '');
    _model = TextEditingController(text: printer?.model ?? '');
    _serial = TextEditingController(text: printer?.serialNumber ?? '');
    _hours = TextEditingController(
      text: (printer?.totalPrintHours ?? 0) == 0
          ? ''
          : formatHours(printer!.totalPrintHours),
    );
    _notes = TextEditingController(text: printer?.notes ?? '');
    _purchaseDate = printer?.purchaseDate;
    _buildPlate = printer?.buildPlate;
    _loadNozzles();
  }

  Future<void> _loadNozzles() async {
    final printer = widget.printer;
    if (printer?.id == null) {
      setState(() {
        _nozzles = <_NozzleDraft>[_NozzleDraft(position: 1)];
      });
      return;
    }

    final loaded = await NozzleRepository().forPrinter(printer!.id!);
    if (!mounted) return;
    setState(() {
      _nozzles = loaded.isEmpty
          ? <_NozzleDraft>[
              _NozzleDraft(
                position: 1,
                type: printer.nozzleType,
                size: printer.nozzleSize,
                hours: printer.totalPrintHours,
              ),
            ]
          : loaded.map(_NozzleDraft.fromNozzle).toList();
    });
  }

  void _addNozzle() {
    final nozzles = _nozzles;
    if (nozzles == null) return;
    setState(() {
      nozzles.add(_NozzleDraft(position: nozzles.length + 1));
    });
  }

  Future<void> _removeNozzle(_NozzleDraft draft) async {
    final nozzles = _nozzles;
    if (nozzles == null || nozzles.length <= 1) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${draft.name}?'),
        content: const Text(
          'Any maintenance tasks assigned to this nozzle are removed with it. '
          'Past log entries are kept.',
        ),
        actions: <Widget>[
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
    if (confirmed != true || !mounted) return;

    setState(() => nozzles.remove(draft));
    // The card is still in the tree for this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => draft.dispose());
  }

  @override
  void dispose() {
    _name.dispose();
    _manufacturer.dispose();
    _model.dispose();
    _serial.dispose();
    _hours.dispose();
    _notes.dispose();
    for (final draft in _nozzles ?? const <_NozzleDraft>[]) {
      draft.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPurchaseDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _purchaseDate ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null) setState(() => _purchaseDate = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final nozzles = _nozzles;
    if (nozzles == null || nozzles.isEmpty) return;
    setState(() => _saving = true);

    final existing = widget.printer;
    final primary = nozzles.first;
    final printer = Printer(
      id: existing?.id,
      name: _name.text.trim(),
      manufacturer: _manufacturer.text.trim(),
      model: _model.text.trim(),
      serialNumber: _serial.text.trim(),
      purchaseDate: _purchaseDate,
      totalPrintHours: double.tryParse(_hours.text.trim().replaceAll(',', '.')) ?? 0,
      // The legacy columns mirror the first nozzle, so older backups and any
      // code that has not been told about nozzles still shows something.
      nozzleType: primary.type,
      nozzleSize: primary.sizeController.text.trim(),
      buildPlate: _buildPlate,
      notes: _notes.text.trim(),
      archived: existing?.archived ?? false,
      // The Moonraker link is managed from the printer's Prints tab, not here;
      // saving the form must not drop it.
      moonrakerUrl: existing?.moonrakerUrl,
      moonrakerApiKey: existing?.moonrakerApiKey,
      lastSyncedAt: existing?.lastSyncedAt,
      createdAt: existing?.createdAt ?? DateTime.now(),
    );

    try {
      final int printerId;
      if (_isEditing) {
        await _repository.update(printer);
        printerId = existing!.id!;
      } else {
        printerId = await _repository.insert(printer);
        if (_seedDefaults) {
          // The clock starts now, so a machine added today does not open with
          // eight immediately-overdue jobs.
          await _tasks.seedDefaultSchedules(
            printerId: printerId,
            at: DateTime.now(),
            hours: printer.totalPrintHours,
          );
        }
      }

      final nozzleRepository = NozzleRepository();
      final kept = <int>{};
      for (var i = 0; i < nozzles.length; i++) {
        final draft = nozzles[i];
        final nozzle = draft.toNozzle(printerId, i + 1);
        if (draft.id == null) {
          draft.id = await nozzleRepository.insert(nozzle);
          // Without this the cleanup below would delete the nozzle that was
          // just added, since it is not among the ids the form started with.
          kept.add(draft.id!);
        } else {
          await nozzleRepository.update(nozzle);
          kept.add(draft.id!);
        }
      }

      if (_isEditing) {
        final stored = await nozzleRepository.forPrinter(printerId);
        for (final nozzle in stored) {
          if (nozzle.id != null && !kept.contains(nozzle.id)) {
            await nozzleRepository.delete(nozzle.id!);
          }
        }
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSnack(context, 'Could not save printer: $error');
    }
  }

  Widget _nozzleCard(_NozzleDraft draft) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    draft.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if ((_nozzles?.length ?? 0) > 1)
                  IconButton(
                    tooltip: 'Remove nozzle',
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () => _removeNozzle(draft),
                  ),
              ],
            ),
            TextFormField(
              controller: draft.labelController,
              decoration: const InputDecoration(
                labelText: 'Label (optional)',
                hintText: 'e.g. Hardened 0.4',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            PresetChoiceField(
              label: 'Type',
              presets: nozzleTypes,
              value: draft.type,
              hint: 'e.g. CHT brass',
              onChanged: (value) => setState(() => draft.type = value),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextFormField(
                    controller: draft.sizeController,
                    decoration: const InputDecoration(
                      labelText: 'Size',
                      hintText: 'e.g. 0.4 mm',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: draft.hoursController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Print hours',
                      suffixText: 'h',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit printer' : 'Add printer'),
        // A sheet's buttons live in its bottom bar, so the title bar does not
        // also offer a back chevron.
        automaticallyImplyLeading: !isMacOS,
      ),
      bottomNavigationBar: isMacOS
          ? MacSheetButtonBar(
              onCancel: () => Navigator.of(context).pop(),
              onDone: _save,
              doneLabel: _isEditing ? 'Save' : 'Add Printer',
              busy: _saving,
            )
          : null,
      body: Form(
        key: _formKey,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, isMacOS ? 16 : 96),
          children: [
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Voron 2.4',
                border: OutlineInputBorder(),
              ),
              validator: (value) =>
                  (value == null || value.trim().isEmpty) ? 'Give it a name' : null,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _manufacturer,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Manufacturer',
                      hintText: 'Prusa',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _model,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Model',
                      hintText: 'MK4S',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _serial,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Serial number',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: _pickPurchaseDate,
              borderRadius: BorderRadius.circular(4),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Purchase date',
                  border: OutlineInputBorder(),
                  suffixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(
                  _purchaseDate == null ? 'Not set' : formatDate(_purchaseDate!),
                ),
              ),
            ),
            if (_purchaseDate != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => setState(() => _purchaseDate = null),
                  icon: const Icon(Icons.clear, size: 18),
                  label: const Text('Clear date'),
                ),
              ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _hours,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Total print hours',
                helperText: 'Your best estimate — drives hour-based reminders.',
                suffixText: 'h',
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
            const SizedBox(height: 24),
            SectionHeader(
              title: 'Nozzles',
              trailing: _nozzles == null ? null : '${_nozzles!.length}',
            ),
            if (_nozzles == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...<Widget>[
              for (final draft in _nozzles!) _nozzleCard(draft),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addNozzle,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add nozzle'),
                ),
              ),
            ],
            const SizedBox(height: 12),
            PresetChoiceField(
              label: 'Build plate installed',
              presets: buildPlateTypes,
              value: _buildPlate,
              hint: 'e.g. Textured G10',
              onChanged: (value) => _buildPlate = value,
            ),
            if (!_isEditing) ...[
              const SizedBox(height: 4),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _seedDefaults,
                onChanged: (value) =>
                    setState(() => _seedDefaults = value ?? false),
                title: const Text('Start with the eight essentials'),
                subtitle: const Text(
                  'Adds the usual jobs (nozzle, belts, fans, rods, screws…) with '
                  'their intervals counting from today. Editable afterwards.',
                ),
              ),
            ],
            const SizedBox(height: 24),
            const SectionHeader(title: 'Notes'),
            TextFormField(
              controller: _notes,
              maxLines: 4,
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
              label: Text(_isEditing ? 'Save changes' : 'Add printer'),
            ),
          ],
        ),
      ),
    );
  }
}

/// One nozzle being edited in the form. Controllers are created with the
/// printer and disposed with it (or when the card is removed).
class _NozzleDraft {
  _NozzleDraft({
    this.id,
    required this.position,
    String? label,
    this.type,
    String? size,
    double hours = 0,
  })  : labelController = TextEditingController(text: label ?? ''),
        sizeController = TextEditingController(text: size ?? ''),
        hoursController = TextEditingController(
          text: hours == 0 ? '' : formatHours(hours),
        );

  factory _NozzleDraft.fromNozzle(Nozzle nozzle) => _NozzleDraft(
        id: nozzle.id,
        position: nozzle.position,
        label: nozzle.label,
        type: nozzle.nozzleType,
        size: nozzle.nozzleSize,
        hours: nozzle.totalPrintHours,
      );

  int? id;
  final int position;
  final TextEditingController labelController;
  final TextEditingController sizeController;
  final TextEditingController hoursController;
  String? type;

  String get name {
    final trimmed = labelController.text.trim();
    return trimmed.isEmpty ? 'Nozzle $position' : trimmed;
  }

  Nozzle toNozzle(int printerId, int position) => Nozzle(
        id: id,
        printerId: printerId,
        position: position,
        label: labelController.text,
        nozzleType: type,
        nozzleSize: sizeController.text,
        totalPrintHours: double.tryParse(
              hoursController.text.trim().replaceAll(',', '.'),
            ) ??
            0,
      );

  void dispose() {
    labelController.dispose();
    sizeController.dispose();
    hoursController.dispose();
  }
}
