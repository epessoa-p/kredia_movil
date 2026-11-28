import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/session_controller.dart';
import '../../services/api_service.dart';
import '../../services/error_log_service.dart';
import '../../theme/app_theme.dart';
import '../../theme/module_colors.dart';
import '../../utils/api_errors.dart';
import '../../utils/currency.dart';
import '../../utils/number_utils.dart';
import '../../utils/upper_case_formatter.dart';
import 'finance_common.dart';

IconData accountIcon(String? type) => switch (type) {
      'capital' => Icons.savings_rounded,
      'caja_chica' => Icons.wallet_rounded,
      'banco' => Icons.account_balance_rounded,
      'billetera' => Icons.phone_android_rounded,
      _ => Icons.account_balance_wallet_rounded,
    };

/// Cuentas de tesorería: total arriba, una tarjeta por cuenta y "Nueva cuenta".
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key, required this.api, required this.logger, required this.session});

  final ApiService api;
  final ErrorLogService logger;
  final SessionController session;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  Map<String, dynamic> _data = {};
  bool _loading = true;
  String? _error;

  bool _can(String p) => widget.session.permissions.contains(p);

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
      _data = await widget.api.financeAccounts();
    } catch (e, st) {
      if (isUnexpectedApiError(e)) await widget.logger.logError(module: 'finanzas', error: e, stackTrace: st, endpoint: '/finance/accounts');
      _error = apiErrorMessage(e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openForm([Map<String, dynamic>? account]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AccountFormSheet(api: widget.api, account: account, types: mapList(_data['types'])),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final accounts = mapList(_data['data']);
    return Scaffold(
      appBar: financeAppBar('Cuentas'),
      backgroundColor: AppPalette.background,
      floatingActionButton: _can('accounts.create')
          ? FloatingActionButton.extended(
              backgroundColor: financeColor,
              foregroundColor: Colors.white,
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add),
              label: const Text('Nueva cuenta'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? FinanceError(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    children: [
                      FinanceTotalCard(label: 'Total en cuentas activas', value: Currency.format(asDouble(_data['total']))),
                      const SizedBox(height: 12),
                      if (accounts.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text('Aún no tienes cuentas. Crea tus cuentas (banco, caja chica, capital…) para registrar ingresos, transferencias y pagar gastos.',
                              textAlign: TextAlign.center),
                        ),
                      ...accounts.map((a) => _AccountTile(
                            account: a,
                            onTap: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AccountDetailScreen(
                                    api: widget.api,
                                    logger: widget.logger,
                                    session: widget.session,
                                    accountId: asInt(a['id']),
                                    accounts: accounts,
                                    types: mapList(_data['types']),
                                  ),
                                ),
                              );
                              _load();
                            },
                          )),
                    ],
                  ),
                ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account, required this.onTap});

  final Map<String, dynamic> account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = account['active'] == true;
    final meta = [
      account['type_label'],
      if ((account['bank_name'] ?? '').toString().isNotEmpty) account['bank_name'],
      if (account['branch'] != null) account['branch'],
      if (!active) 'Inactiva',
    ].join(' · ');
    return Opacity(
      opacity: active ? 1 : .55,
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          onTap: onTap,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: ModuleColors.soft(financeColor), borderRadius: AppShape.borderRadius),
            child: Icon(accountIcon(account['type']?.toString()), color: financeColor),
          ),
          title: Text(account['name'].toString(), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(meta, style: const TextStyle(fontSize: AppFontSize.xs)),
          trailing: Text(Currency.format(asDouble(account['balance'])),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: AppFontSize.md)),
        ),
      ),
    );
  }
}

/// Detalle de una cuenta: saldo grande, Ingreso/egreso y Transferir (hoja inferior) y el extracto.
class AccountDetailScreen extends StatefulWidget {
  const AccountDetailScreen({
    super.key,
    required this.api,
    required this.logger,
    required this.session,
    required this.accountId,
    required this.accounts,
    required this.types,
  });

  final ApiService api;
  final ErrorLogService logger;
  final SessionController session;
  final int accountId;
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> types;

  @override
  State<AccountDetailScreen> createState() => _AccountDetailScreenState();
}

class _AccountDetailScreenState extends State<AccountDetailScreen> {
  Map<String, dynamic> _account = {};
  final List<Map<String, dynamic>> _movements = [];
  int _page = 1;
  int _lastPage = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  bool _can(String p) => widget.session.permissions.contains(p);

  @override
  void initState() {
    super.initState();
    _load();
  }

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
      final page = more ? _page + 1 : 1;
      final data = await widget.api.financeAccountMovements(widget.accountId, page: page);
      _account = data['account'] is Map ? Map<String, dynamic>.from(data['account']) : {};
      if (!more) _movements.clear();
      _movements.addAll(mapList(data['data']));
      _page = asInt(data['meta']?['current_page'], fallback: 1);
      _lastPage = asInt(data['meta']?['last_page'], fallback: 1);
    } catch (e, st) {
      if (isUnexpectedApiError(e)) await widget.logger.logError(module: 'finanzas', error: e, stackTrace: st, endpoint: '/finance/accounts/movements');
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

  Future<void> _openActions() async {
    final others = widget.accounts.where((a) => asInt(a['id']) != widget.accountId && a['active'] == true).toList();
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _MovementSheet(api: widget.api, account: _account, others: others),
    );
    if (done == true) _load();
  }

  Future<void> _cancel(Map<String, dynamic> mv) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Anular movimiento'),
        content: Text(mv['origin'] == 'transfer'
            ? 'Se anularán las dos cuentas de la transferencia. ¿Continuar?'
            : '¿Anular "${mv['concept']}"? Se registrará el movimiento contrario.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppPalette.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Anular'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.cancelFinanceMovement(asInt(mv['id']));
      if (mounted) showSnack(context, 'Movimiento anulado.');
      _load();
    } catch (e) {
      if (mounted) showSnack(context, apiErrorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _account['active'] == true;
    return Scaffold(
      appBar: financeAppBar(_account['name']?.toString() ?? 'Cuenta', actions: [
        if (_can('accounts.edit') && _account.isNotEmpty)
          IconButton(
            tooltip: 'Editar',
            icon: const Icon(Icons.edit_rounded),
            onPressed: () async {
              final saved = await showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => AccountFormSheet(api: widget.api, account: _account, types: widget.types),
              );
              if (saved == true) _load();
            },
          ),
      ]),
      backgroundColor: AppPalette.background,
      floatingActionButton: _can('account-movements.create') && active
          ? FloatingActionButton.extended(
              backgroundColor: financeColor,
              foregroundColor: Colors.white,
              onPressed: _openActions,
              icon: const Icon(Icons.swap_vert_rounded),
              label: const Text('Movimiento'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? FinanceError(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.extentAfter < 200 && !_loadingMore && _page < _lastPage) _load(more: true);
                      return false;
                    },
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                      children: [
                        FinanceTotalCard(
                          label: 'Saldo actual',
                          value: Currency.format(asDouble(_account['balance'])),
                          caption: [
                            _account['type_label'],
                            if ((_account['bank_name'] ?? '').toString().isNotEmpty) _account['bank_name'],
                            if ((_account['account_number'] ?? '').toString().isNotEmpty) 'N.º ${_account['account_number']}',
                            if (!active) 'Inactiva',
                          ].join(' · '),
                        ),
                        const SectionTitle('EXTRACTO'),
                        if (_movements.isEmpty)
                          const Padding(padding: EdgeInsets.all(24), child: Text('Sin movimientos todavía.', textAlign: TextAlign.center)),
                        ..._movements.map((mv) => _MovementTile(
                              mv: mv,
                              onCancel: mv['can_cancel'] == true && _can('account-movements.delete') ? () => _cancel(mv) : null,
                            )),
                        if (_loadingMore) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
                      ],
                    ),
                  ),
                ),
    );
  }
}

class _MovementTile extends StatelessWidget {
  const _MovementTile({required this.mv, this.onCancel});

  final Map<String, dynamic> mv;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final income = mv['type'] == 'income';
    final cancelled = mv['cancelled'] == true;
    final strike = cancelled ? TextDecoration.lineThrough : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        dense: true,
        leading: Icon(income ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            color: cancelled ? AppPalette.textMuted : (income ? AppPalette.success : AppPalette.danger)),
        title: Text(mv['concept'].toString(), style: TextStyle(decoration: strike, fontWeight: FontWeight.w600)),
        subtitle: Text(
          '${fmtDate(mv['occurred_on'])} · ${mv['origin_label']}${cancelled ? ' · ANULADO' : ''}'
          '${(mv['reference'] ?? '').toString().isNotEmpty ? ' · Ref. ${mv['reference']}' : ''}',
          style: const TextStyle(fontSize: AppFontSize.xs),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('${income ? '+' : '−'}${Currency.format(asDouble(mv['amount']))}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  decoration: strike,
                  color: cancelled ? AppPalette.textMuted : (income ? AppPalette.success : AppPalette.danger),
                )),
            Text('Saldo ${Currency.format(asDouble(mv['balance_after']))}', style: const TextStyle(fontSize: AppFontSize.xs, color: AppPalette.textMuted)),
          ],
        ),
        onLongPress: onCancel,
        onTap: onCancel == null
            ? null
            : () => showModalBottomSheet<void>(
                  context: context,
                  builder: (ctx) => SafeArea(
                    child: ListTile(
                      leading: const Icon(Icons.cancel_outlined, color: AppPalette.danger),
                      title: const Text('Anular movimiento'),
                      onTap: () {
                        Navigator.pop(ctx);
                        onCancel!();
                      },
                    ),
                  ),
                ),
      ),
    );
  }
}

/// Hoja inferior con dos pestañas: Ingreso / egreso y Transferir.
class _MovementSheet extends StatefulWidget {
  const _MovementSheet({required this.api, required this.account, required this.others});

  final ApiService api;
  final Map<String, dynamic> account;
  final List<Map<String, dynamic>> others;

  @override
  State<_MovementSheet> createState() => _MovementSheetState();
}

class _MovementSheetState extends State<_MovementSheet> {
  final _amount = TextEditingController();
  final _concept = TextEditingController();
  final _reference = TextEditingController();
  String _tab = 'move';
  String _type = 'income';
  int? _toAccountId;
  DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;
  final String _requestId = newRequestId();

  @override
  void dispose() {
    _amount.dispose();
    _concept.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.replaceAll(',', '.')) ?? 0;
    if (amount <= 0) return setState(() => _error = 'Ingresa un importe mayor a 0.');
    if (_tab == 'move' && _concept.text.trim().isEmpty) return setState(() => _error = 'Ingresa el concepto.');
    if (_tab == 'transfer' && _toAccountId == null) return setState(() => _error = 'Elige la cuenta de destino.');

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_tab == 'move') {
        await widget.api.createFinanceMovement(
          accountId: asInt(widget.account['id']),
          type: _type,
          amount: amount,
          concept: _concept.text.trim(),
          date: _date,
          reference: _reference.text.trim(),
          requestId: '$_requestId-mv',
        );
      } else {
        await widget.api.transferFinance(
          fromAccountId: asInt(widget.account['id']),
          toAccountId: _toAccountId!,
          amount: amount,
          concept: _concept.text.trim(),
          date: _date,
          requestId: '$_requestId-tr',
        );
      }
      if (mounted) {
        showSnack(context, _tab == 'transfer' ? 'Transferencia registrada.' : (_type == 'income' ? 'Ingreso registrado.' : 'Egreso registrado.'));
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
              Text(widget.account['name']?.toString() ?? '', style: Theme.of(context).textTheme.titleMedium),
              Text('Saldo ${Currency.format(asDouble(widget.account['balance']))}', style: const TextStyle(color: AppPalette.textMuted)),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'move', icon: Icon(Icons.swap_vert_rounded), label: Text('Ingreso / egreso')),
                  ButtonSegment(value: 'transfer', icon: Icon(Icons.compare_arrows_rounded), label: Text('Transferir')),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() {
                  _tab = s.first;
                  _error = null;
                }),
              ),
              const SizedBox(height: 12),
              if (_tab == 'move')
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'income', icon: Icon(Icons.arrow_downward_rounded), label: Text('Ingreso')),
                    ButtonSegment(value: 'expense', icon: Icon(Icons.arrow_upward_rounded), label: Text('Egreso')),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() => _type = s.first),
                )
              else if (widget.others.isEmpty)
                const Text('Necesitas otra cuenta activa para transferir.', style: TextStyle(color: AppPalette.warning))
              else
                DropdownButtonFormField<int>(
                  initialValue: _toAccountId,
                  decoration: const InputDecoration(labelText: 'Cuenta de destino *'),
                  items: widget.others
                      .map((a) => DropdownMenuItem(value: asInt(a['id']), child: Text('${a['name']} (${Currency.format(asDouble(a['balance']))})')))
                      .toList(),
                  onChanged: (v) => setState(() => _toAccountId = v),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(labelText: 'Importe *', prefixText: Currency.prefix),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _concept,
                maxLength: 255,
                decoration: InputDecoration(labelText: _tab == 'move' ? 'Concepto *' : 'Concepto (opcional)', counterText: ''),
              ),
              if (_tab == 'move') ...[
                const SizedBox(height: 12),
                TextField(controller: _reference, maxLength: 100, decoration: const InputDecoration(labelText: 'Referencia', counterText: '')),
              ],
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_rounded),
                title: Text('Fecha: ${fmtDate(_date.toIso8601String())}'),
                trailing: const Icon(Icons.edit_calendar_rounded),
                onTap: _pickDate,
              ),
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: AppPalette.danger))),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: financeColor),
                onPressed: _saving || (_tab == 'transfer' && widget.others.isEmpty) ? null : _save,
                icon: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_rounded),
                label: Text(_tab == 'transfer' ? 'Transferir' : 'Registrar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Alta / edición de cuenta. El saldo inicial solo se pide en el alta.
class AccountFormSheet extends StatefulWidget {
  const AccountFormSheet({super.key, required this.api, required this.types, this.account});

  final ApiService api;
  final List<Map<String, dynamic>> types;
  final Map<String, dynamic>? account;

  @override
  State<AccountFormSheet> createState() => _AccountFormSheetState();
}

class _AccountFormSheetState extends State<AccountFormSheet> {
  late final _name = TextEditingController(text: widget.account?['name']?.toString() ?? '');
  late final _bank = TextEditingController(text: widget.account?['bank_name']?.toString() ?? '');
  late final _number = TextEditingController(text: widget.account?['account_number']?.toString() ?? '');
  late final _notes = TextEditingController(text: widget.account?['notes']?.toString() ?? '');
  final _opening = TextEditingController();
  late String _type = widget.account?['type']?.toString() ?? 'banco';
  late bool _active = widget.account?['active'] != false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.account != null;

  List<Map<String, dynamic>> get _types => widget.types.isNotEmpty
      ? widget.types
      : const [
          {'key': 'capital', 'label': 'Capital'},
          {'key': 'caja_chica', 'label': 'Caja chica'},
          {'key': 'banco', 'label': 'Banco'},
          {'key': 'billetera', 'label': 'Billetera digital'},
          {'key': 'otro', 'label': 'Otro'},
        ];

  @override
  void dispose() {
    for (final c in [_name, _bank, _number, _notes, _opening]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) return setState(() => _error = 'Ingresa el nombre de la cuenta.');
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.saveFinanceAccount({
        'name': _name.text.trim(),
        'type': _type,
        'bank_name': _bank.text.trim(),
        'account_number': _number.text.trim(),
        'notes': _notes.text.trim(),
        if (!_editing) 'opening_balance': double.tryParse(_opening.text.replaceAll(',', '.')) ?? 0,
        if (_editing) 'active': _active,
      }, accountId: _editing ? asInt(widget.account!['id']) : null);
      if (mounted) {
        showSnack(context, _editing ? 'Cuenta actualizada.' : 'Cuenta creada.');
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
              Text(_editing ? 'Editar cuenta' : 'Nueva cuenta', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                inputFormatters: const [UpperCaseTextFormatter()],
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Nombre *', hintText: 'BANCO UNIÓN, CAJA CHICA…', counterText: ''),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Tipo *'),
                items: _types.map((t) => DropdownMenuItem(value: t['key'].toString(), child: Text(t['label'].toString()))).toList(),
                onChanged: (v) => setState(() => _type = v ?? 'banco'),
              ),
              const SizedBox(height: 12),
              TextField(controller: _bank, maxLength: 100, decoration: const InputDecoration(labelText: 'Banco / entidad', counterText: '')),
              const SizedBox(height: 12),
              TextField(controller: _number, maxLength: 60, decoration: const InputDecoration(labelText: 'N.º de cuenta', counterText: '')),
              if (!_editing) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _opening,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: InputDecoration(labelText: 'Saldo inicial', prefixText: Currency.prefix, helperText: 'Se registra como «Saldo inicial» en el extracto.'),
                ),
              ],
              const SizedBox(height: 12),
              TextField(controller: _notes, maxLength: 500, decoration: const InputDecoration(labelText: 'Notas', counterText: '')),
              if (_editing)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                  title: const Text('Cuenta activa'),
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
