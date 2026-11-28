import 'package:flutter/material.dart';

import '../../app/session_controller.dart';
import '../../services/api_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/api_errors.dart';
import '../../utils/number_utils.dart';
import '../../utils/upper_case_formatter.dart';
import 'expense_form_screen.dart';
import 'expenses_screen.dart';
import 'finance_common.dart';

/// Proveedores: lista con búsqueda, alta/edición y "Registrar pago".
class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key, required this.api, required this.session});

  final ApiService api;
  final SessionController session;

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  bool _can(String p) => widget.session.permissions.contains(p);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _items = mapList((await widget.api.suppliers(query: _search.text.trim()))['data']);
    } catch (e) {
      _error = apiErrorMessage(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Map<String, dynamic>? s]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SupplierSheet(api: widget.api, supplier: s),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: financeAppBar('Proveedores'),
      backgroundColor: AppPalette.background,
      floatingActionButton: _can('suppliers.create')
          ? FloatingActionButton.extended(
              backgroundColor: financeColor,
              foregroundColor: Colors.white,
              onPressed: () => _edit(),
              icon: const Icon(Icons.add),
              label: const Text('Nuevo proveedor'),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Buscar por nombre o NIT',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: _load),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? FinanceError(message: _error!, onRetry: _load)
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                          children: [
                            if (_items.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Sin proveedores.', textAlign: TextAlign.center)),
                            ..._items.map((s) => Card(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  child: ListTile(
                                    title: Text(s['name'].toString(),
                                        style: TextStyle(fontWeight: FontWeight.w700, color: s['active'] == true ? null : AppPalette.textMuted)),
                                    subtitle: Text(
                                      [
                                        if ((s['tax_id'] ?? '').toString().isNotEmpty) 'NIT ${s['tax_id']}',
                                        if ((s['phone'] ?? '').toString().isNotEmpty) s['phone'],
                                        if (s['active'] != true) 'Inactivo',
                                      ].join(' · '),
                                      style: const TextStyle(fontSize: AppFontSize.xs),
                                    ),
                                    onTap: _can('suppliers.edit') ? () => _edit(s) : null,
                                    trailing: _can('expenses.create') && s['active'] == true
                                        ? IconButton(
                                            tooltip: 'Registrar pago',
                                            icon: const Icon(Icons.payments_rounded, color: financeColor),
                                            onPressed: () => Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => ExpenseFormScreen(
                                                  api: widget.api,
                                                  tab: expenseTabs.firstWhere((t) => t.group == 'supplier'),
                                                  prefill: {'supplier_id': asInt(s['id'])},
                                                ),
                                              ),
                                            ),
                                          )
                                        : null,
                                  ),
                                )),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}

class _SupplierSheet extends StatefulWidget {
  const _SupplierSheet({required this.api, this.supplier});

  final ApiService api;
  final Map<String, dynamic>? supplier;

  @override
  State<_SupplierSheet> createState() => _SupplierSheetState();
}

class _SupplierSheetState extends State<_SupplierSheet> {
  late final Map<String, TextEditingController> _c = {
    for (final k in ['name', 'tax_id', 'contact_name', 'phone', 'email', 'address', 'notes'])
      k: TextEditingController(text: widget.supplier?[k]?.toString() ?? ''),
  };
  late bool _active = widget.supplier?['active'] != false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.supplier != null;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_c['name']!.text.trim().isEmpty) return setState(() => _error = 'Ingresa el nombre del proveedor.');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.saveSupplier({
        for (final e in _c.entries) e.key: e.value.text.trim(),
        if (_editing) 'active': _active,
      }, supplierId: _editing ? asInt(widget.supplier!['id']) : null);
      if (mounted) {
        showSnack(context, _editing ? 'Proveedor actualizado.' : 'Proveedor creado.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() => _error = apiErrorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String key, String label, {TextInputType? type, bool upper = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: _c[key],
          keyboardType: type,
          inputFormatters: upper ? const [UpperCaseTextFormatter()] : null,
          decoration: InputDecoration(labelText: label),
        ),
      );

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
              Text(_editing ? 'Editar proveedor' : 'Nuevo proveedor', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              _field('name', 'Nombre *', upper: true),
              _field('tax_id', 'NIT / RUC'),
              _field('contact_name', 'Contacto'),
              _field('phone', 'Teléfono', type: TextInputType.phone),
              _field('email', 'Email', type: TextInputType.emailAddress),
              _field('address', 'Dirección'),
              _field('notes', 'Notas'),
              if (_editing)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                  title: const Text('Activo'),
                ),
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: AppPalette.danger))),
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
