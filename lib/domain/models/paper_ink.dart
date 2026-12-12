import 'package:flutter/material.dart';

/// Resolve presets at paint time. Documents, stamps and favourite slots keep
/// the original colours so that changing paper never rewrites the drawing.
enum PaperInk {
  original,
  bright;

  static const presets = <int>[
    0xFF1A3FA0,
    0xFF0F172A,
    0xFFDC2626,
    0xFF059669,
    0xFF7C3AED,
    0xFFD97706,
    0xFF0284C7,
    0xFFBE185D,
  ];
  // Exact RGB values in toolbar order. Unlike legacy pastel presets, these
  // are already the final ink colours on dark paper.
  static const darkDefault = 0xFF00FF00;
  static const darkPresets = <int>[
    0xFF000000,
    0xFF008000,
    0xFF00C0FF,
    darkDefault,
    0xFF3333CC,
    0xFF808080,
    0xFFFF0000,
    0xFFFF00FF,
    0xFFFF8000,
    0xFFFFFF00,
    0xFFFFFFFF,
  ];

  static const _onDark = <int, int>{
    0xFF1A3FA0: 0xFF79BCFF,
    0xFF0F172A: 0xFFFFFFFF,
    0xFFDC2626: 0xFFFF8383,
    0xFF059669: 0xFF53F2A6,
    0xFF7C3AED: 0xFFC4A1FF,
    0xFFD97706: 0xFFFFD15C,
    0xFF0284C7: 0xFF50E5FF,
    0xFFBE185D: 0xFFFF91D0,
    0xFF1E293B: 0xFFF1F5F9,
    0xFF0D9488: 0xFF5EEAD4,
    0xFFEA580C: 0xFFFF9955,
    0xFFFDE047: 0xFFFFED4A,
    0xFF86EFAC: 0xFF78FF94,
    0xFFF9A8D4: 0xFFFF80CD,
    0xFF93C5FD: 0xFF71D5FF,
    0xFFFDBA74: 0xFFFFAC4B,
    0xFFC4B5FD: 0xFFCF98FF,
    0xFFFF1744: 0xFFFF6275,
    0xFF00B8D4: 0xFF56ECFF,
    0xFF00C853: 0xFF65FF93,
    0xFFD500F9: 0xFFFB80FF,
  };
  static bool dark(Color color) => color.computeLuminance() < 0.18;
  static PaperInk forPaper(Color color, {bool enabled = true}) =>
      enabled && dark(color) ? bright : original;
  int resolve(int argb) {
    if (this == original) return argb;
    final mapped = _onDark[argb | 0xFF000000];
    return mapped == null
        ? argb
        : ((argb & 0xFF000000) | (mapped & 0x00FFFFFF));
  }

  Color color(int argb) => Color(resolve(argb));
}
