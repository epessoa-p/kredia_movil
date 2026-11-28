import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/module_colors.dart';
import '../../utils/currency.dart';
import '../../utils/number_utils.dart';

/// Origen del dinero elegido: 'account' + accountId, o 'cash' + sessionId.
class SourceSelection {
  const SourceSelection({required this.source, this.accountId, this.sessionId});

  final String source;
  final int? accountId;
  final int? sessionId;

  bool get isValid => source == 'account' ? accountId != null : sessionId != null;

  Map<String, dynamic> toJson() => {
        'source': source,
        if (source == 'account') 'finance_account_id': accountId,
        if (source == 'cash') 'cash_register_session_id': sessionId,
      };
}

/// Selector reutilizable "¿De dónde sale el dinero?": Cuenta (con su saldo) o Caja (turnos abiertos
/// con el efectivo esperado en el cajón). Recibe la respuesta de `GET /finance/options`.
class SourcePicker extends StatefulWidget {
  const SourcePicker({super.key, required this.options, required this.onChanged});

  final Map<String, dynamic> options;
  final ValueChanged<SourceSelection> onChanged;

  @override
  State<SourcePicker> createState() => _SourcePickerState();
}

class _SourcePickerState extends State<SourcePicker> {
  static const _color = ModuleColors.finance;
  late String _source;
  int? _accountId;
  int? _sessionId;

  List<Map<String, dynamic>> _list(String key) {
    final v = widget.options[key];
    return v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : [];
  }

  List<String> get _sources => _list('sources').map((s) => s['key'].toString()).toList();

  @override
  void initState() {
    super.initState();
    final accounts = _list('accounts');
    final sessions = _list('open_sessions');
    final preferred = widget.options['preferred_session_id'];
    _accountId = accounts.isNotEmpty ? asInt(accounts.first['id']) : null;
    _sessionId = preferred != null ? asInt(preferred) : (sessions.isNotEmpty ? asInt(sessions.first['id']) : null);
    // Por defecto: la caja propia si está abierta; si no, la primera cuenta.
    _source = (preferred != null || accounts.isEmpty || !_sources.contains('account')) ? 'cash' : 'account';
    if (!_sources.contains(_source) && _sources.isNotEmpty) _source = _sources.first;
    WidgetsBinding.instance.addPostFrameCallback((_) => _emit());
  }

  void _emit() => widget.onChanged(SourceSelection(source: _source, accountId: _accountId, sessionId: _sessionId));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = _list('accounts');
    final sessions = _list('open_sessions');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppShape.radius),
        border: Border.all(color: AppPalette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('¿De dónde sale el dinero? *', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (_sources.length > 1)
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'account', icon: Icon(Icons.account_balance_rounded), label: Text('Cuenta')),
                ButtonSegment(value: 'cash', icon: Icon(Icons.point_of_sale_rounded), label: Text('Caja')),
              ],
              selected: {_source},
              onSelectionChanged: (s) {
                setState(() => _source = s.first);
                _emit();
              },
            ),
          const SizedBox(height: 8),
          if (_source == 'account')
            if (accounts.isEmpty)
              _empty('No hay cuentas activas. Créalas en Finanzas › Cuentas.')
            else
              ...accounts.map((a) => _option(
                    selected: _accountId == asInt(a['id']),
                    title: a['name'].toString(),
                    subtitle: a['type_label']?.toString() ?? '',
                    amount: asDouble(a['balance']),
                    onTap: () {
                      setState(() => _accountId = asInt(a['id']));
                      _emit();
                    },
                  ))
          else if (sessions.isEmpty)
            _empty('No hay caja abierta. Abre caja para pagar en efectivo${_sources.contains('account') ? ', o elige una cuenta' : ''}.')
          else
            ...sessions.map((s) => _option(
                  selected: _sessionId == asInt(s['id']),
                  title: s['label'].toString(),
                  subtitle: 'En el cajón${s['branch'] != null ? ' · ${s['branch']}' : ''}',
                  amount: asDouble(s['expected']),
                  onTap: () {
                    setState(() => _sessionId = asInt(s['id']));
                    _emit();
                  },
                )),
        ],
      ),
    );
  }

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(text, style: const TextStyle(color: AppPalette.warning, fontSize: AppFontSize.sm)),
      );

  Widget _option({
    required bool selected,
    required String title,
    required String subtitle,
    required double amount,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: selected ? ModuleColors.soft(_color) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppShape.radius),
          side: BorderSide(color: selected ? _color : AppPalette.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppShape.radius),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, color: selected ? _color : AppPalette.textMuted, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.base)),
                      if (subtitle.isNotEmpty)
                        Text(subtitle, style: const TextStyle(color: AppPalette.textMuted, fontSize: AppFontSize.xs)),
                    ],
                  ),
                ),
                Text(Currency.format(amount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: AppFontSize.base)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
