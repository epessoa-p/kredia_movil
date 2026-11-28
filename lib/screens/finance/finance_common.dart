import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/module_colors.dart';

/// Utilidades compartidas por las pantallas de Finanzas (color del módulo: ModuleColors.finance).
const Color financeColor = ModuleColors.finance;

List<Map<String, dynamic>> mapList(dynamic value) =>
    value is List ? value.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];

/// "2026-11-21" → "21/11/2026".
String fmtDate(dynamic iso) {
  final s = iso?.toString() ?? '';
  final d = DateTime.tryParse(s);
  if (d == null) return s;
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

const monthNames = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

AppBar financeAppBar(String title, {List<Widget>? actions, PreferredSizeWidget? bottom}) => AppBar(
      title: Text(title),
      backgroundColor: financeColor,
      foregroundColor: Colors.white,
      actions: actions,
      bottom: bottom,
    );

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(message),
    backgroundColor: error ? AppPalette.danger : AppPalette.success,
  ));
}

/// Mensaje de error a pantalla completa con botón "Reintentar".
class FinanceError extends StatelessWidget {
  const FinanceError({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 40, color: AppPalette.textMuted),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
            ],
          ),
        ),
      );
}

/// Tarjeta con un total grande (saldo, total gastado…).
class FinanceTotalCard extends StatelessWidget {
  const FinanceTotalCard({super.key, required this.label, required this.value, this.caption, this.onTap, this.trailing});

  final String label;
  final String value;
  final String? caption;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: AppShape.borderRadius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(), style: const TextStyle(fontSize: AppFontSize.xs, color: AppPalette.textMuted, letterSpacing: .4)),
                    const SizedBox(height: 4),
                    Text(value, style: const TextStyle(fontSize: AppFontSize.xl, fontWeight: FontWeight.w800, color: financeColor)),
                    if (caption != null) ...[
                      const SizedBox(height: 2),
                      Text(caption!, style: const TextStyle(fontSize: AppFontSize.sm, color: AppPalette.textMuted)),
                    ],
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// Encabezado de grupo dentro de una lista.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
        child: Text(text, style: const TextStyle(fontSize: AppFontSize.sm, fontWeight: FontWeight.w700, color: financeColor)),
      );
}
