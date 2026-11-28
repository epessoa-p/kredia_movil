import 'package:flutter/material.dart';

import '../../app/session_controller.dart';
import '../../services/api_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/module_colors.dart';
import '../../utils/api_errors.dart';
import '../../utils/number_utils.dart';
import '../../utils/upper_case_formatter.dart';
import 'finance_common.dart';

/// Categorías de gasto agrupadas por tipo: Gastos generales · Servicios básicos · Pagos a proveedores · Pagos a personal.
class ExpenseCategoriesScreen extends StatefulWidget {
  const ExpenseCategoriesScreen({super.key, required this.api, required this.session});

  final ApiService api;
  final SessionController session;

  @override
  State<ExpenseCategoriesScreen> createState() => _ExpenseCategoriesScreenState();
}

class _ExpenseCategoriesScreenState extends State<ExpenseCategoriesScreen> {
  Map<String, dynamic> _data = {};
  bool _loading = true;
  String? _error;

  bool _can(String p) => widget.session.permissions.contains(p);

  /// Tipos visibles: "Pago a proveedor" solo con el plan Finanzas.
  List<Map<String, dynamic>> get _types =>
      mapList(_data['types']).where((t) => t['key'] != 'supplier' || _can('suppliers.view')).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _data = await widget.api.expenseCategories();
    } catch (e) {
      _error = apiErrorMessage(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Map<String, dynamic>? cat]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CategorySheet(api: widget.api, types: _types, category: cat),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final all = mapList(_data['data']);
    return Scaffold(
      appBar: financeAppBar('Categorías de gasto'),
      backgroundColor: AppPalette.background,
      floatingActionButton: _can('expense-categories.create')
          ? FloatingActionButton.extended(
              backgroundColor: financeColor,
              foregroundColor: Colors.white,
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Nueva categoría'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? FinanceError(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                    children: [
                      for (final t in _types) ...[
                        SectionTitle(t['title'].toString().toUpperCase()),
                        ...all.where((c) => c['type'] == t['key']).map((c) => Card(
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
                                title: Text(c['name'].toString(),
                                    style: TextStyle(fontWeight: FontWeight.w700, color: c['active'] == true ? null : AppPalette.textMuted)),
                                subtitle: Text(
                                  [
                                    if (c['frequency_label'] != null) c['frequency_label'],
                                    '${c['expenses_count'] ?? 0} gastos',
                                    if (c['active'] != true) 'Inactiva',
                                  ].join(' · '),
                                  style: const TextStyle(fontSize: AppFontSize.xs),
                                ),
                                trailing: _can('expense-categories.edit') ? const Icon(Icons.edit_rounded, size: 18) : null,
                                onTap: _can('expense-categories.edit') ? () => _edit(c) : null,
                              ),
                            )),
                      ],
                    ],
                  ),
                ),
    );
  }
}

class _CategorySheet extends StatefulWidget {
  const _CategorySheet({required this.api, required this.types, this.category});

  final ApiService api;
  final List<Map<String, dynamic>> types;
  final Map<String, dynamic>? category;

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  late final _name = TextEditingController(text: widget.category?['name']?.toString() ?? '');
  late String _type = widget.category?['type']?.toString() ?? 'general';
  late String _frequency = widget.category?['frequency']?.toString() ?? 'monthly';
  late bool _active = widget.category?['active'] != false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.category != null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Ingresa el nombre de la categoría.');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.saveExpenseCategory({
        'name': _name.text.trim(),
        'type': _type,
        if (_type == 'service') 'frequency': _frequency,
        if (_editing) 'active': _active,
      }, categoryId: _editing ? asInt(widget.category!['id']) : null);
      if (mounted) {
        showSnack(context, _editing ? 'Categoría actualizada.' : 'Categoría creada.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() => _error = apiErrorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_editing ? 'Editar categoría' : 'Nueva categoría', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                maxLength: 100,
                inputFormatters: const [UpperCaseTextFormatter()],
                decoration: const InputDecoration(labelText: 'Nombre *', counterText: ''),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: widget.types.any((t) => t['key'] == _type) ? _type : null,
                decoration: const InputDecoration(labelText: 'Tipo *'),
                items: widget.types.map((t) => DropdownMenuItem(value: t['key'].toString(), child: Text(t['label'].toString()))).toList(),
                onChanged: (v) => setState(() => _type = v ?? 'general'),
              ),
              if (_type == 'service') ...[
                const SizedBox(height: 12),
                const Text('Se paga'),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [ButtonSegment(value: 'monthly', label: Text('Mensual')), ButtonSegment(value: 'yearly', label: Text('Anual'))],
                  selected: {_frequency},
                  onSelectionChanged: (s) => setState(() => _frequency = s.first),
                ),
              ],
              if (_editing)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  activeThumbColor: ModuleColors.finance,
                  onChanged: (v) => setState(() => _active = v),
                  title: const Text('Activa'),
                ),
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppPalette.danger))),
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: financeColor),
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: const Text('Guardar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
