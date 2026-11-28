import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../services/api_service.dart';
import '../../services/error_log_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/api_errors.dart';
import 'file_ready_sheet.dart';

/// Imprimir un documento: elegir tamaño (80 mm, media carta, carta) → descargar el PDF →
/// abrirlo para imprimir o compartirlo (WhatsApp, correo…). Mismo diseño que la web.
Future<void> printDocument(
  BuildContext context, {
  required ApiService api,
  required ErrorLogService logger,
  required String path,
  required String title,
  required Color color,
  String? shareText,
}) async {
  final size = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: const TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text(
              'Se descarga en PDF. Luego puedes abrirlo para imprimir o compartirlo (WhatsApp, correo…).',
              style: TextStyle(fontSize: AppFontSize.sm, color: AppPalette.textMuted),
            ),
            const SizedBox(height: 10),
            for (final option in const [
              ('ticket', Icons.receipt_rounded, 'Ticket (80 mm)', 'Para impresora de tickets'),
              ('half', Icons.article_rounded, 'Media carta', 'Hoja carta cortada a la mitad'),
              ('letter', Icons.description_rounded, 'Hoja carta', 'Para impresora común o para enviar'),
            ])
              ListTile(
                leading: Icon(option.$2, color: color),
                title: Text(option.$3),
                subtitle: Text(option.$4),
                onTap: () => Navigator.pop(ctx, option.$1),
              ),
          ],
        ),
      ),
    ),
  );
  if (size == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(const SnackBar(content: Text('Preparando el documento…'), duration: Duration(seconds: 2)));
  try {
    final dir = await getTemporaryDirectory();
    final file = await api.downloadPrint(path, size: size, dir: dir.path,
        fallbackName: '${path.replaceAll('/', '-')}-$size.pdf');
    if (!context.mounted) return;
    await showFileReadySheet(context, path: file, title: '$title listo', shareText: shareText ?? title);
  } catch (e, st) {
    if (isUnexpectedApiError(e)) {
      await logger.logError(module: 'print', error: e, stackTrace: st, endpoint: '/print/$path');
    }
    messenger.showSnackBar(SnackBar(
      content: Text(apiErrorMessage(e, fallback: 'No se pudo preparar el documento.')),
      backgroundColor: AppPalette.danger,
    ));
  }
}
