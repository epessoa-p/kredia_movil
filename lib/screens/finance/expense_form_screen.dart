import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/api_errors.dart';
import '../../utils/currency.dart';
import '../../utils/number_utils.dart';
import '../../utils/upper_case_formatter.dart';
import 'expenses_screen.dart';
import 'finance_common.dart';
import 'source_picker.dart';

/// Alta de gasto; los campos cambian según la pestaña:
///  - Gastos: Categoría* (solo generales) y Descripción*.
///  - Proveedores: Proveedor* (+ «Nuevo»); la categoría es «PAGO A PROVEEDORES» (o «Concepto» si hay varias).
///  - Personal: Personal*; la categoría es «PAGO A PERSONAL».
///  - Servicios: Servicio* (LUZ, AGUA…).
/// Debajo: Importe*, Fecha* (no futura), Sucursal, Referencia, Notas y ¿De dónde sale el dinero?
class ExpenseFormScreen extends StatefulWidget {
  const ExpenseFormScreen({super.key, required this.api, required this.tab, this.prefill});

  final ApiService api;
  final ExpenseTab tab;
  final Map<String, dynamic>? prefill;

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  final _description = TextEditingController();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  final String _requestId = newRequestId();

  Map<String, dynamic> _options = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;
  Map<String, String> _fieldErrors = {};

  int? _categoryId;
  int? _supplierId;
  int? _personalId;
  int? _branchId;
  DateTime _date = DateTime.now();
  SourceSelection? _source;

  String get _group => widget.tab.group;

  @override
  void initState() {
    super.initState();
    final p = widget.prefill ?? {};
    if (p['amount'] != null) _amount.text = asDouble(p['amount']).toStringAsFixed(2);
    _categoryId = p['expense_type_id'] != null ? asInt(p['expense_type_id']) : null;
    _supplierId = p['supplier_id'] != null ? asInt(p['supplier_id']) : null;
    _personalId = p['personal_id'] != null ? asInt(p['personal_id']) : null;
    _load();
  }

  @override
  void dispose() {
    for (final c in [_description, _amount, _reference, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _options = await widget.api.financeOptions(group: _group);
      _categoryId ??= _options['default_category_id'] != null ? asInt(_options['default_category_id']) : null;
    } catch (e) {
      _error = apiErrorMessage(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _categories => mapList(_options['categories']);

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d != null) setState(() => _date = d);
  }

  Future<void> _newSupplier() async {
    final name = TextEditingController();
    final taxId = TextEditingController();
    final phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nuevo proveedor'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, inputFormatters: const [UpperCaseTextFormatter()], decoration: const InputDecoration(labelText: 'Nombre *')),
            TextField(controller: taxId, decoration: const InputDecoration(labelText: 'NIT')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Teléfono')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      final res = await widget.api.saveSupplier({'name': name.text.trim(), 'tax_id': taxId.text.trim(), 'phone': phone.text.trim()});
      final s = Map<String, dynamic>.from(res['data'] as Map);
      setState(() {
        _options['suppliers'] = [...mapList(_options['suppliers']), s];
        _supplierId = asInt(s['id']);
      });
    } catch (e) {
      if (mounted) showSnack(context, apiErrorMessage(e), error: true);
    }
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.replaceAll(',', '.')) ?? 0;
    final errors = <String, String>{};
    if (_group == 'supplier' && _supplierId == null) errors['supplier_id'] = 'Elige el proveedor.';
    if (_group == 'staff' && _personalId == null) errors['personal_id'] = 'Elige a la persona.';
    if ((_group == 'general' || _group == 'service') && _categoryId == null) {
      errors['expense_type_id'] = _group == 'service' ? 'Elige el servicio.' : 'Elige la categoría.';
    }
    if (_group == 'general' && _description.text.trim().isEmpty) errors['description'] = 'Describe el gasto.';
    if (amount <= 0) errors['amount'] = 'Ingresa un importe mayor a 0.';
    if (_source == null || !_source!.isValid) errors['source'] = 'Elige de dónde sale el dinero.';
    if (errors.isNotEmpty) return setState(() => _fieldErrors = errors);

    setState(() {
      _saving = true;
      _fieldErrors = {};
      _error = null;
    });
    try {
      final res = await widget.api.createExpense({
        'group': _group,
        'expense_type_id': ?_categoryId,
        'supplier_id': ?_supplierId,
        'personal_id': ?_personalId,
        'branch_id': ?_branchId,
        'amount': amount,
        'spent_on': '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
        if (_description.text.trim().isNotEmpty) 'description': _description.text.trim(),
        if (_reference.text.trim().isNotEmpty) 'reference': _reference.text.trim(),
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        ..._source!.toJson(),
      }, requestId: _requestId);
      if (mounted) {
        showSnack(context, res['message']?.toString() ?? 'Gasto registrado.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() => _error = apiErrorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _placeholder {
    final now = DateTime.now();
    return switch (_group) {
      'supplier' => 'Pago a {proveedor} (se completa solo)',
      'staff' => 'Pago a {persona} (se completa solo)',
      'service' => '{SERVICIO} · ${monthNames[now.month - 1]} ${now.year} (se completa solo)',
      _ => 'Ej.: compra de papel para impresora',
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: financeAppBar(widget.tab.newLabel),
      backgroundColor: AppPalette.background,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _options.isEmpty && _error != null
              ? FinanceError(message: _error!, onRetry: _load)
              : SafeArea(child: _form()),
    );
  }

  Widget _form() {
    final categories = _categories;
    final suppliers = mapList(_options['suppliers']);
    final personal = mapList(_options['personal']);
    final branches = mapList(_options['branches']);
    final validCategory = categories.any((c) => asInt(c['id']) == _categoryId) ? _categoryId : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_group == 'supplier')
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                initialValue: _supplierId,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Proveedor *', errorText: _fieldErrors['supplier_id']),
                items: suppliers.map((s) => DropdownMenuItem(value: asInt(s['id']), child: Text(s['name'].toString()))).toList(),
                onChanged: (v) => setState(() => _supplierId = v),
              ),
            ),
            IconButton(tooltip: 'Nuevo proveedor', onPressed: _newSupplier, icon: const Icon(Icons.add_business_rounded, color: financeColor)),
          ]),
        if (_group == 'staff')
          DropdownButtonFormField<int>(
            initialValue: _personalId,
            isExpanded: true,
            decoration: InputDecoration(labelText: 'Personal *', errorText: _fieldErrors['personal_id']),
            items: personal.map((p) => DropdownMenuItem(value: asInt(p['id']), child: Text(p['name'].toString()))).toList(),
            onChanged: (v) => setState(() => _personalId = v),
          ),
        // Proveedor / personal: la categoría está oculta salvo que haya más de una del grupo ("Concepto").
        if ((_group == 'supplier' || _group == 'staff') && categories.length > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: validCategory,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Concepto'),
            items: categories.map((c) => DropdownMenuItem(value: asInt(c['id']), child: Text(c['name'].toString()))).toList(),
            onChanged: (v) => setState(() => _categoryId = v),
          ),
        ],
        if (_group == 'general' || _group == 'service')
          DropdownButtonFormField<int>(
            initialValue: validCategory,
            isExpanded: true,
            decoration: InputDecoration(labelText: _group == 'service' ? 'Servicio *' : 'Categoría *', errorText: _fieldErrors['expense_type_id']),
            items: categories.map((c) => DropdownMenuItem(value: asInt(c['id']), child: Text(c['display_name'].toString()))).toList(),
            onChanged: (v) => setState(() => _categoryId = v),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _description,
          maxLength: 255,
          decoration: InputDecoration(
            labelText: _group == 'general' ? 'Descripción *' : 'Descripción',
            hintText: _placeholder,
            counterText: '',
            errorText: _fieldErrors['description'],
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(labelText: 'Importe *', prefixText: Currency.prefix, errorText: _fieldErrors['amount']),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: _pickDate,
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Fecha *', suffixIcon: Icon(Icons.event_rounded)),
                child: Text(fmtDate(_date.toIso8601String())),
              ),
            ),
          ),
        ]),
        if (branches.length > 1) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            initialValue: _branchId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Sucursal'),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('La de la caja / cuenta')),
              ...branches.map((b) => DropdownMenuItem<int?>(value: asInt(b['id']), child: Text(b['name'].toString()))),
            ],
            onChanged: (v) => setState(() => _branchId = v),
          ),
        ],
        const SizedBox(height: 12),
        TextField(controller: _reference, maxLength: 100, decoration: const InputDecoration(labelText: 'Referencia', hintText: 'N.º de factura o recibo', counterText: '')),
        const SizedBox(height: 12),
        TextField(controller: _notes, maxLength: 500, decoration: const InputDecoration(labelText: 'Notas', counterText: '')),
        const SizedBox(height: 16),
        SourcePicker(options: _options, onChanged: (s) => _source = s),
        if (_fieldErrors['source'] != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(_fieldErrors['source']!, style: const TextStyle(color: AppPalette.danger))),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: AppPalette.danger))),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: financeColor),
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check_rounded),
          label: const Text('Registrar gasto'),
        ),
      ],
    );
  }
}
