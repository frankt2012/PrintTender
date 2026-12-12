import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../data/repositories.dart';
import '../mac_controls.dart';
import '../macos_theme.dart';
import '../widgets.dart';

/// The spare-parts shelf: what is on it, how low it is, and the two actions
/// that matter — use one, or put more back.
class PartsScreen extends StatefulWidget {
  const PartsScreen({super.key});

  @override
  State<PartsScreen> createState() => _PartsScreenState();
}

class _PartsScreenState extends State<PartsScreen> {
  final _repository = PartRepository();

  List<Part> _parts = const <Part>[];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final parts = await _repository.all();
      if (!mounted) return;
      setState(() {
        _parts = parts;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _edit([Part? part]) async {
    final saved = await showDialog<Part>(
      context: context,
      builder: (_) => _PartDialog(part: part),
    );
    if (saved == null) return;
    if (saved.id == null) {
      await _repository.insert(saved);
    } else {
      await _repository.update(saved);
    }
    await _load();
  }

  Future<void> _useOne(Part part) async {
    await _repository.consume(part.id!, 1);
    await _load();
    if (!mounted) return;
    showSnack(context, 'Used one ${part.name}');
  }

  Future<void> _restock(Part part, int quantity) async {
    await _repository.restock(part.id!, quantity);
    await _load();
    if (!mounted) return;
    showSnack(context, 'Added $quantity to ${part.name}');
  }

  Future<void> _delete(Part part) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${part.name}?'),
        content: const Text(
          'It leaves the shelf and the reorder list. Past maintenance entries '
          'keep the part they recorded.',
        ),
        actions: <Widget>[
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
    await _repository.delete(part.id!);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final lowStock = _parts.where((part) => part.isLowStock).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Spare parts'),
        automaticallyImplyLeading: !isMacOS,
        actions: <Widget>[
          // A sheet has no back button on macOS, so it needs its own way out,
          // and the Mac puts "add" in the title bar rather than in a FAB.
          if (isMacOS)
            IconButton(
              tooltip: 'Add part',
              icon: const Icon(Icons.add),
              onPressed: () => _edit(),
            ),
          if (lowStock > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Chip(
                avatar: Icon(
                  Icons.warning_amber_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
                label: Text('$lowStock low'),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
      bottomNavigationBar: isMacOS
          ? MacSheetButtonBar(
              onCancel: () => Navigator.of(context).pop(),
              doneLabel: 'Done',
              onDone: () => Navigator.of(context).pop(),
            )
          : null,
      floatingActionButton: isMacOS
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Add part'),
            ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorView(error: _error!, onRetry: _load);
    if (_parts.isEmpty) {
      return const EmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'No spare parts yet',
        message:
            'Track nozzles, PTFE, filters and lubricant here, and PrintTender '
            'will tell you what is running low and take stock off when you log '
            'a job.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: _parts.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final part = _parts[index];
        return _PartTile(
          part: part,
          onTap: () => _edit(part),
          onUseOne: () => _useOne(part),
          onRestock: (quantity) => _restock(part, quantity),
          onDelete: () => _delete(part),
        );
      },
    );
  }
}

class _PartTile extends StatelessWidget {
  const _PartTile({
    required this.part,
    required this.onTap,
    required this.onUseOne,
    required this.onRestock,
    required this.onDelete,
  });

  final Part part;
  final VoidCallback onTap;
  final VoidCallback onUseOne;
  final ValueChanged<int> onRestock;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final low = part.isLowStock;
    final details = <String>[
      part.stockLabel.replaceAll(' left', ''),
      if ((part.category ?? '').isNotEmpty) part.category!,
      if ((part.location ?? '').isNotEmpty) part.location!,
    ];

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.inventory_2_outlined,
                color: low ? theme.colorScheme.error : theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(part.name, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      details.join('  ·  '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StockChip(part: part),
              PopupMenuButton<String>(
                tooltip: 'Part',
                onSelected: (value) {
                  if (value == 'use') onUseOne();
                  if (value == 'restock1') onRestock(1);
                  if (value == 'restock5') onRestock(5);
                  if (value == 'edit') onTap();
                  if (value == 'delete') onDelete();
                },
                itemBuilder: (context) => <PopupMenuEntry<String>>[
                  const PopupMenuItem<String>(
                    value: 'use',
                    child: Text('Use one'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(
                    value: 'restock1',
                    child: Text('Restock 1'),
                  ),
                  const PopupMenuItem<String>(
                    value: 'restock5',
                    child: Text('Restock 5'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem<String>(
                    value: 'edit',
                    child: Text('Edit'),
                  ),
                  const PopupMenuItem<String>(
                    value: 'delete',
                    child: Text('Delete'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StockChip extends StatelessWidget {
  const _StockChip({required this.part});

  final Part part;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final low = part.isLowStock;
    final color = low ? theme.colorScheme.error : theme.colorScheme.primary;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        part.quantity <= 0 ? 'Out' : '${part.quantity}',
        style: theme.textTheme.labelMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _PartDialog extends StatefulWidget {
  const _PartDialog({this.part});

  final Part? part;

  @override
  State<_PartDialog> createState() => _PartDialogState();
}

class _PartDialogState extends State<_PartDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _category;
  late final TextEditingController _quantity;
  late final TextEditingController _reorder;
  late final TextEditingController _cost;
  late final TextEditingController _supplier;
  late final TextEditingController _location;
  late final TextEditingController _notes;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final part = widget.part;
    _name = TextEditingController(text: part?.name ?? '');
    _category = TextEditingController(text: part?.category ?? '');
    _quantity = TextEditingController(text: (part?.quantity ?? 0).toString());
    _reorder = TextEditingController(text: (part?.reorderLevel ?? 0).toString());
    _cost = TextEditingController(
      text: part?.unitCost == null ? '' : formatHours(part!.unitCost!),
    );
    _supplier = TextEditingController(text: part?.supplier ?? '');
    _location = TextEditingController(text: part?.location ?? '');
    _notes = TextEditingController(text: part?.notes ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _category.dispose();
    _quantity.dispose();
    _reorder.dispose();
    _cost.dispose();
    _supplier.dispose();
    _location.dispose();
    _notes.dispose();
    super.dispose();
  }

  int _int(TextEditingController controller) =>
      int.tryParse(controller.text.trim()) ?? 0;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    final now = DateTime.now();
    final existing = widget.part;
    final part = Part(
      id: existing?.id,
      name: _name.text.trim(),
      category: _category.text.trim(),
      quantity: _int(_quantity),
      reorderLevel: _int(_reorder),
      unitCost: double.tryParse(_cost.text.trim().replaceAll(',', '.')),
      supplier: _supplier.text.trim(),
      location: _location.text.trim(),
      notes: _notes.text.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    // The list owns the write, so the dialog cannot half-save.
    if (!mounted) return;
    Navigator.of(context).pop(part);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.part == null ? 'Add part' : 'Edit part'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextFormField(
                  controller: _name,
                  autofocus: widget.part == null,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'e.g. Brass nozzle 0.4',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) =>
                      (value == null || value.trim().isEmpty) ? 'Name it' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _category,
                  decoration: const InputDecoration(
                    labelText: 'Category (optional)',
                    hintText: 'e.g. Nozzles',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _quantity,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'In stock',
                          border: OutlineInputBorder(),
                        ),
                        validator: _nonNegative,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _reorder,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Reorder at',
                          helperText: 'Flag when at or below',
                          border: OutlineInputBorder(),
                        ),
                        validator: _nonNegative,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _cost,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Unit cost (optional)',
                    prefixText: r'$ ',
                    border: OutlineInputBorder(),
                  ),
                  validator: _nonNegative,
                ),
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _supplier,
                        decoration: const InputDecoration(
                          labelText: 'Supplier (optional)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _location,
                        decoration: const InputDecoration(
                          labelText: 'Where (optional)',
                          hintText: 'e.g. Shelf B2',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notes,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }

  String? _nonNegative(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
    if (parsed == null) return 'Enter a number';
    if (parsed < 0) return 'Cannot be negative';
    return null;
  }
}
