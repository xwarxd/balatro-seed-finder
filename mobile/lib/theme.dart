import 'package:flutter/material.dart';

import 'models.dart';

class AppColors {
  static const bg = Color(0xFF12161C);
  static const panel = Color(0xFF1A2029);
  static const panel2 = Color(0xFF212936);
  static const line = Color(0xFF2E3846);
  static const text = Color(0xFFE6E9EE);
  static const muted = Color(0xFF8B96A8);
  static const accent = Color(0xFFF0A63A);
  static const accent2 = Color(0xFF3AA0F0);
  static const good = Color(0xFF3CC47C);
  static const bad = Color(0xFFE5534B);

  static const common = Color(0xFF4F9EE8);
  static const uncommon = Color(0xFF3CC47C);
  static const rare = Color(0xFFE5534B);
  static const legendary = Color(0xFFB26CF0);
  static const tarot = Color(0xFFC48BE0);
  static const planet = Color(0xFF4FC3D9);
  static const spectral = Color(0xFF6F8CF0);
  static const voucher = Color(0xFFE0B84F);
  static const tag = Color(0xFF9AA7B8);
  static const card = Color(0xFFC9CED6);
}

Color colorForKind(String kind, {String? rarity}) {
  switch (kind) {
    case 'joker':
    case 'legendary':
      switch (rarity) {
        case 'uncommon':
          return AppColors.uncommon;
        case 'rare':
          return AppColors.rare;
        case 'legendary':
          return AppColors.legendary;
        default:
          return kind == 'legendary' ? AppColors.legendary : AppColors.common;
      }
    case 'tarot':
      return AppColors.tarot;
    case 'planet':
      return AppColors.planet;
    case 'spectral':
      return AppColors.spectral;
    case 'voucher':
      return AppColors.voucher;
    case 'card':
      return AppColors.card;
    default:
      return AppColors.tag;
  }
}

/// Short label for an item's kind: "rare", "tarot", "voucher"...
String kindLabel(CatalogItem it) {
  if (it.kind == 'joker') return it.rarity ?? 'joker';
  return it.kind;
}

Color colorForItem(CatalogItem? it) => it == null ? AppColors.tag : colorForKind(it.kind, rarity: it.rarity);

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.accent, brightness: Brightness.dark).copyWith(
    primary: AppColors.accent,
    onPrimary: const Color(0xFF1B1204),
    secondary: AppColors.accent2,
    surface: AppColors.bg,
    onSurface: AppColors.text,
    surfaceContainerLowest: AppColors.bg,
    surfaceContainerLow: AppColors.panel,
    surfaceContainer: AppColors.panel,
    surfaceContainerHigh: AppColors.panel2,
    surfaceContainerHighest: AppColors.panel2,
    outline: AppColors.line,
    outlineVariant: AppColors.line,
    error: AppColors.bad,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, brightness: Brightness.dark);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.bg,
    appBarTheme: const AppBarTheme(backgroundColor: AppColors.bg, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 1),
    cardTheme: const CardThemeData(
      color: AppColors.panel,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)), side: BorderSide(color: AppColors.line)),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.line, space: 1),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.panel2,
      side: const BorderSide(color: AppColors.line),
      labelStyle: const TextStyle(color: AppColors.text, fontSize: 13),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    textTheme: base.textTheme.apply(bodyColor: AppColors.text, displayColor: AppColors.text),
  );
}

const mono = TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 0.5);
