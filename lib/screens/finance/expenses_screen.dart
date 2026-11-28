import 'package:flutter/material.dart';

import '../../app/session_controller.dart';
import '../../services/api_service.dart';
import '../../services/error_log_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/module_colors.dart';
import '../../utils/api_errors.dart';
import '../../utils/currency.dart';
import '../../utils/number_utils.dart';
import 'expense_form_screen.dart';
import 'finance_common.dart';

/// Pestañas de Gastos (cada tipo en la suya, sin repetirse).
class ExpenseTab {
  const ExpenseTab(this.group, this.label, this.icon, this.newLabel);

  final String group;
  final String label;
  final IconData icon;
  final String newLabel;
}

const expenseTabs = [
  ExpenseTab('general', 'Gastos', Icons.receipt_long_rounded, 'Nuevo gasto'),
  ExpenseTab('supplier', 'Proveedores', Icons.local_shipping_rounded, 'Pago a proveedor'),
  ExpenseTab('staff', 'Personal', Icons.badge_rounded, 'Pago a personal'),
  ExpenseTab('service', 'Servicios', Icons.bolt_rounded, 'Pago de servicio'),
];

/// Gastos: barra inferior Gastos · Proveedores · Personal · Servicios.
/// "Proveedores" solo aparece si el plan incluye Finanzas (permiso suppliers.view).
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key, required this.api, required this.logger, required this.session});

  final ApiService api;
  final ErrorLogService logger;
  final SessionController session;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  int _index = 0;
  late DateTimeRange _period = _currentMonth();
  final _keys = <String, GlobalKey<_ExpenseListState>>{};

  static DateTimeRange _currentMonth() {
    final now = DateTime.now();
    return DateTimeRange(start: DateTime(now.year, now.month, 1), end: DateTime(now.year, now.month + 1, 0));
  }

  List<ExpenseTab> get _tabs => expenseTabs
      .where((t) => t.group != 'supplier' || widget.session.permissions.contains('suppliers.view'))
      .toList();

  bool get _canCreate => widget.session.permissions.contains('expenses.create');

  Future<void> _pickPeriod() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _period,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 31)),
      helpText: 'Periodo de gastos',
    );
    if (picked != null) setState(() => _period = picked);
  }

  Future<void> _create(ExpenseTab tab, {Map<String, dynamic>? prefill}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ExpenseFormScreen(api: widget.api, tab: tab, prefill: prefill)),
    );
    if (saved == true) _keys[tab.group]?.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    final tab = tabs[_index.clamp(0, tabs.length - 1)];
    final key = _keys.putIfAbsent(tab.group, () => GlobalKey<_ExpenseListState>());

    return Scaffold(
      appBar: financeAppBar('Gastos · ${tab.label}'),
      backgroundColor: AppPalette.background,
      floatingActionButton: _canCreate
          ? FloatingActionButton.extended(
              heroTag: 'fab-${tab.group}',
              backgroundColor: financeColor,
              foregroundColor: Colors.white,
              onPressed: () => _create(tab),
              icon: const Icon(Icons.add),
              label: Text(tab.newLabel),
            )
          : null,
      body: _ExpenseList(
        key: key,
        api: widget.api,
        logger: widget.logger,
        session: widget.session,
        group: tab.group,
        period: _period,
        onPickPeriod: _pickPeriod,
        onRegisterService: (prefill) => _create(tab, prefill: prefill),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index.clamp(0, tabs.length - 1),
        indicatorColor: ModuleColors.soft(financeColor),
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label)],
      ),
    );
  }
}

class _ExpenseList extends StatefulWidget {
  const _ExpenseList({
    super.key,
    required this.api,
    required this.logger,
    required this.session,
    required this.group,
    required this.period,
    required this.onPickPeriod,
    required this.onRegisterService,
  });

  final ApiService api;
  final ErrorLogService logger;
  final SessionController session;
  final String group;
  final DateTimeRange period;
  final VoidCallback onPickPeriod;
  final void Function(Map<String, dynamic> prefill) onRegisterService;

  @override
  State<_ExpenseList> createState() => _ExpenseListState();
}

class _ExpenseListState extends State<_ExpenseList> {
  final List<Map<String, dynamic>> _items = [];
  double _total = 0;
  int _count = 0;
  int _page = 1;
  int _lastPage = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  Map<String, dynamic>? _basics;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(covariant _ExpenseList old) {
    super.didUpdateWidget(old);
    if (old.period != widget.period || old.group != widget.group) reload();
  }

  Future<void> reload() => _load();

  Future<void> _load({bool more = false}) async {
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
        _error = null;
      }
    });
    try {
      final data = await widget.api.expenses(
        from: widget.period.start,
        to: widget.period.end,
        group: widget.group,
        page: more ? _page + 1 : 1,
      );
      if (!more) _items.clear();
      _items.addAll(mapList(data['data']));
      _total = asDouble(data['total']);
      _count = asInt(data['count']);
      _page = asInt(data['meta']?['current_page'], fallback: 1);
      _lastPage = asInt(data['meta']?['last_page'], fallback: 1);
      if (widget.group == 'service' && !more) await _loadBasics();
    } catch (e, st) {
      if (isUnexpectedApiError(e)) await widget.logger.logError(module: 'finanzas', error: e, stackTrace: st, endpoint: '/finance/expenses');
      _error = apiErrorMessage(e);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _loadBasics() async {
    try {
      _basics = await widget.api.basicServices(_month);
    } catch (_) {
      _basics = null;
    }
    if (mounted) setState(() {});
  }

  void _shiftMonth(int delta) {
    _month = DateTime(_month.year, _month.month + delta);
    _loadBasics();
  }

  Future<void> _openDetail(Map<String, dynamic> e) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExpenseDetailSheet(
        api: widget.api,
        expense: e,
        canCancel: widget.session.permissions.contains('expenses.delete'),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _newService() async {
    final name = TextEditingController();
    String frequency = 'monthly';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Nuevo servicio básico'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Nombre *', hintText: 'LUZ, AGUA, HOSTING…'),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'monthly', label: Text('Mensual')), ButtonSegment(value: 'yearly', label: Text('Anual'))],
                selected: {frequency},
                onSelectionChanged: (s) => setLocal(() => frequency = s.first),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      await widget.api.saveExpenseCategory({'name': name.text.trim(), 'type': 'service', 'frequency': frequency});
      if (mounted) showSnack(context, 'Servicio creado.');
      _loadBasics();
    } catch (e) {
      if (mounted) showSnack(context, apiErrorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return FinanceError(message: _error!, onRetry: _load);

    final p = widget.period;
    return RefreshIndicator(
      onRefresh: _load,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 200 && !_loadingMore && _page < _lastPage) _load(more: true);
          return false;
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            if (widget.group == 'service' && _basics != null) ...[
              _BasicsCard(
                basics: _basics!,
                onPrev: () => _shiftMonth(-1),
                onNext: () => _shiftMonth(1),
                canCreate: widget.session.permissions.contains('expenses.create'),
                canAddService: widget.session.permissions.contains('expense-categories.create'),
                onRegister: widget.onRegisterService,
                onNewService: _newService,
              ),
              const SizedBox(height: 12),
            ],
            FinanceTotalCard(
              label: 'Total gastado',
              value: Currency.format(_total),
              caption: '${fmtDate(p.start.toIso8601String())} – ${fmtDate(p.end.toIso8601String())} · $_count ${_count == 1 ? 'gasto' : 'gastos'} · Toca para cambiar el periodo',
              onTap: widget.onPickPeriod,
              trailing: const Icon(Icons.date_range_rounded, color: financeColor),
            ),
            const SizedBox(height: 8),
            if (_items.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('No hay gastos en este periodo.', textAlign: TextAlign.center)),
            ..._items.map((e) => _ExpenseTile(expense: e, onTap: () => _openDetail(e))),
            if (_loadingMore) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          ],
        ),
      ),
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile({required this.expense, required this.onTap});

  final Map<String, dynamic> expense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cancelled = expense['cancelled'] == true;
    final strike = cancelled ? TextDecoration.lineThrough : null;
    final info = [
      expense['number'],
      fmtDate(expense['spent_on']),
      expense['category'],
      if (expense['payee'] != null) expense['payee'],
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        onTap: onTap,
        title: Text(expense['description'].toString(), style: TextStyle(fontWeight: FontWeight.w600, decoration: strike)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(info, style: const TextStyle(fontSize: AppFontSize.xs)),
            Row(children: [
              Icon(expense['source'] == 'account' ? Icons.account_balance_rounded : Icons.point_of_sale_rounded, size: 13, color: financeColor),
              const SizedBox(width: 4),
              Flexible(child: Text(expense['source_label'].toString(), style: const TextStyle(fontSize: AppFontSize.xs))),
              if (cancelled) ...[
                const SizedBox(width: 6),
                const Text('ANULADO', style: TextStyle(fontSize: AppFontSize.xs, color: AppPalette.danger, fontWeight: FontWeight.w700)),
              ],
            ]),
          ],
        ),
        trailing: Text(Currency.format(asDouble(expense['amount'])),
            style: TextStyle(fontWeight: FontWeight.w800, decoration: strike, color: cancelled ? AppPalette.textMuted : AppPalette.text)),
      ),
    );
  }
}

/// "Noviembre 2026 · 3 pagados · 2 pendientes · Bs 680", con flechas para ver otros meses.
class _BasicsCard extends StatelessWidget {
  const _BasicsCard({
    required this.basics,
    required this.onPrev,
    required this.onNext,
    required this.canCreate,
    required this.canAddService,
    required this.onRegister,
    required this.onNewService,
  });

  final Map<String, dynamic> basics;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final bool canCreate;
  final bool canAddService;
  final void Function(Map<String, dynamic> prefill) onRegister;
  final VoidCallback onNewService;

  @override
  Widget build(BuildContext context) {
    final services = mapList(basics['services']);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(tooltip: 'Mes anterior', onPressed: onPrev, icon: const Icon(Icons.chevron_left_rounded)),
                Expanded(
                  child: Column(
                    children: [
                      Text(basics['label'].toString(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: AppFontSize.md)),
                      Text(
                        '${basics['paid_count']} pagados · ${basics['pending_count']} pendientes · ${Currency.format(asDouble(basics['paid_total']))}',
                        style: const TextStyle(fontSize: AppFontSize.xs, color: AppPalette.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(tooltip: 'Mes siguiente', onPressed: onNext, icon: const Icon(Icons.chevron_right_rounded)),
              ],
            ),
            if (services.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: Text('No hay servicios básicos.', textAlign: TextAlign.center)),
            ...services.map((s) {
              final paid = s['paid'] == true;
              final yearly = s['frequency'] == 'yearly';
              final caption = paid
                  ? 'Pagado ${Currency.format(asDouble(s['paid_amount']))}${s['returns_on'] != null ? ' · vuelve el ${fmtDate(s['returns_on'])}' : ''}'
                  : 'Pendiente${s['last_amount'] != null ? ' · último ${Currency.format(asDouble(s['last_amount']))}' : ''}';
              return ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 8),
                leading: Icon(paid ? Icons.check_circle_rounded : Icons.schedule_rounded, color: paid ? AppPalette.success : const Color(0xFFEA580C)),
                title: Row(children: [
                  Flexible(child: Text(s['name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700))),
                  if (yearly) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: ModuleColors.soft(ModuleColors.dashboard), borderRadius: BorderRadius.circular(99)),
                      child: const Text('Anual', style: TextStyle(fontSize: AppFontSize.xs, color: ModuleColors.dashboard)),
                    ),
                  ],
                ]),
                subtitle: Text(caption, style: const TextStyle(fontSize: AppFontSize.xs)),
                trailing: !paid && canCreate
                    ? TextButton(
                        onPressed: () => onRegister({'expense_type_id': asInt(s['id']), if (s['last_amount'] != null) 'amount': asDouble(s['last_amount'])}),
                        child: const Text('Registrar'),
                      )
                    : null,
              );
            }),
            if (canAddService)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: onNewService, icon: const Icon(Icons.add), label: const Text('Nuevo servicio')),
              ),
          ],
        ),
      ),
    );
  }
}

/// Detalle de un gasto, con "Anular" y su motivo.
class ExpenseDetailSheet extends StatefulWidget {
  const ExpenseDetailSheet({super.key, required this.api, required this.expense, required this.canCancel});

  final ApiService api;
  final Map<String, dynamic> expense;
  final bool canCancel;

  @override
  State<ExpenseDetailSheet> createState() => _ExpenseDetailSheetState();
}

class _ExpenseDetailSheetState extends State<ExpenseDetailSheet> {
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    if (_reason.text.trim().isEmpty) return setState(() => _error = 'Indica el motivo de la anulación.');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.cancelExpense(asInt(widget.expense['id']), _reason.text.trim());
      if (mounted) {
        showSnack(context, 'Gasto ${widget.expense['number']} anulado; el dinero volvió a su origen.');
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
    final e = widget.expense;
    final cancelled = e['cancelled'] == true;
    Widget row(String label, dynamic value) => (value == null || value.toString().isEmpty)
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 120, child: Text(label, style: const TextStyle(color: AppPalette.textMuted))),
              Expanded(child: Text(value.toString())),
            ]),
          );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Gasto ${e['number']}', style: const TextStyle(color: AppPalette.textMuted)),
              Text(Currency.format(asDouble(e['amount'])),
                  style: const TextStyle(fontSize: AppFontSize.xl, fontWeight: FontWeight.w800, color: financeColor)),
              Text(e['description'].toString(), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (cancelled)
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(color: ModuleColors.soft(AppPalette.danger), borderRadius: AppShape.borderRadius),
                  child: Text('Anulado: ${e['cancel_reason'] ?? ''}', style: const TextStyle(color: AppPalette.danger)),
                ),
              row('Fecha', fmtDate(e['spent_on'])),
              row('Categoría', e['category']),
              row('A quién', e['payee']),
              row('De dónde salió', e['source_label']),
              row('Sucursal', e['branch']),
              row('Referencia', e['reference']),
              row('Notas', e['notes']),
              row('Registrado por', e['created_by']),
              if (widget.canCancel && !cancelled) ...[
                const Divider(height: 24),
                TextField(controller: _reason, maxLength: 255, decoration: const InputDecoration(labelText: 'Motivo de la anulación *', counterText: '')),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_error!, style: const TextStyle(color: AppPalette.danger))),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: AppPalette.danger),
                  onPressed: _saving ? null : _cancel,
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Anular gasto'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
