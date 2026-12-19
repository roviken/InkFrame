// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class AppTheme {
  static const bg = Color(0xFFF4F5FB);
  static const surface = Color(0xFFFCFCFF);
  static const ink = Color(0xFF191B25);
  static const muted = Color(0xFF85899A);
  static const blue = Color(0xFF3978F6);
  static const purple = Color(0xFF8068F7);
  static const green = Color(0xFF17B66B);
  static const border = Color(0xFFEEF0F6);
  static const tileBg = Color(0xFFF1F3FB);

  static const primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF348DF8), Color(0xFF765BF3)],
  );

  static const cardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Colors.white, Color(0xFFF7F8FF)],
  );

  static const otaGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFEEEAFF), Color(0xFFF7F3FF)],
  );
}

Widget mobileCard({
  required Widget child,
  EdgeInsets padding = const EdgeInsets.all(14),
  Gradient? gradient,
  VoidCallback? onTap,
}) {
  return Builder(builder: (context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: gradient ?? (isDark ? null : AppTheme.cardGradient),
        color: gradient == null && isDark ? const Color(0xFF1F2230) : null,
        border: Border.all(
          color: isDark ? const Color(0xFF2E3244) : AppTheme.border,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: isDark
            ? const []
            : const [
                BoxShadow(
                  color: Color(0x0B2B3262),
                  blurRadius: 22,
                  offset: Offset(0, 8),
                ),
              ],
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (onTap == null) return box;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: box,
    );
  });
}

Widget gradientButton({
  required String label,
  required VoidCallback? onTap,
  EdgeInsets padding = const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Ink(
      padding: padding,
      decoration: BoxDecoration(
        gradient: onTap != null ? AppTheme.primaryGradient : null,
        color: onTap == null ? const Color(0xFFD9DCE5) : null,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Center(
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

class EpaperMiniThumb extends StatelessWidget {
  final double size;
  const EpaperMiniThumb({super.key, this.size = 62});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFFE9E9E7),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFF24262A), width: 3.5),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: [0.36, 0.37, 0.69, 0.70],
            colors: [
              Color(0xFFF5D3AD),
              Color(0xFFE84B37),
              Color(0xFFE84B37),
              Color(0xFF143D3B),
            ],
          ),
        ),
      ),
    );
  }
}
