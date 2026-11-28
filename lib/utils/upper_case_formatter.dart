import 'package:flutter/services.dart';

/// Escribe en MAYÚSCULAS (nombres de cuentas, categorías y proveedores, igual que la web).
class UpperCaseTextFormatter extends TextInputFormatter {
  const UpperCaseTextFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}
