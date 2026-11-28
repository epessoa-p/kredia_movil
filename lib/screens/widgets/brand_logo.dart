import 'package:flutter/material.dart';

/// Logo de Kredia (moneda de oro + K verde con flecha de crecimiento).
/// Fuente vectorial: kredia_web/public/brand/kredia-mark.svg
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.size = 62});

  static const String asset = 'assets/images/kredia-mark.png';

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.29),
      ),
      child: Image.asset(asset, fit: BoxFit.contain),
    );
  }
}
