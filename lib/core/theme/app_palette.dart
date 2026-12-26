import 'package:flutter/material.dart';

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.card,
    required this.cardAlt,
    required this.text,
    required this.mutedText,
    required this.accent,
    required this.onAccent,
    required this.track,
    required this.border,
    required this.warning,
    required this.info,
    required this.success,
    required this.danger,
    required this.brown,
    required this.violet,
    required this.yellow,
  });
  final Color background,
      card,
      cardAlt,
      text,
      mutedText,
      accent,
      onAccent,
      track,
      border,
      warning,
      info,
      success,
      danger,
      brown,
      violet,
      yellow;
  static const dark = AppPalette(
    background: Color(0xFF0A0F11),
    card: Color(0xFF141D20),
    cardAlt: Color(0xFF1D282C),
    text: Color(0xFFEDF3F1),
    mutedText: Color(0xFFA3B3AF),
    accent: Color(0xFF5DCAA5),
    onAccent: Color(0xFF0A0F11),
    track: Color(0xFF26343A),
    border: Color(0xFF374B50),
    warning: Color(0xFFFFB56A),
    info: Color(0xFF8DCBFF),
    success: Color(0xFF86E69E),
    danger: Color(0xFFFF9999),
    brown: Color(0xFFE3B79F),
    violet: Color(0xFFE8ABFF),
    yellow: Color(0xFFFFDB73),
  );
  static const light = AppPalette(
    background: Color(0xFFF7F4EC),
    card: Color(0xFFFFFFFF),
    cardAlt: Color(0xFFF1EEE6),
    text: Color(0xFF1E2B28),
    mutedText: Color(0xFF5B6965),
    accent: Color(0xFF0F6E56),
    onAccent: Color(0xFFFFFFFF),
    track: Color(0xFFDEDACD),
    border: Color(0xFFC9C4B8),
    warning: Color(0xFF803900),
    info: Color(0xFF004F86),
    success: Color(0xFF12632C),
    danger: Color(0xFF9F1623),
    brown: Color(0xFF65412C),
    violet: Color(0xFF652583),
    yellow: Color(0xFF704F00),
  );
  static AppPalette of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  static ThemeData darkTheme() => dark._theme(Brightness.dark);
  static ThemeData lightTheme() => light._theme(Brightness.light);
  ThemeData _theme(Brightness brightness) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          surface: card,
          onSurface: text,
          onSurfaceVariant: mutedText,
          primary: accent,
          onPrimary: onAccent,
          secondary: accent,
          onSecondary: onAccent,
          error: danger,
          onError: onAccent,
          surfaceContainer: card,
          surfaceContainerHigh: card,
          surfaceContainerHighest: cardAlt,
          outline: mutedText,
          outlineVariant: border,
          secondaryContainer: track,
          onSecondaryContainer: text,
        );
    final selected = WidgetStateProperty.resolveWith<Color?>(
      (states) => states.contains(WidgetState.disabled)
          ? null
          : states.contains(WidgetState.selected)
          ? accent
          : null,
    );
    final label = TextStyle(fontFamily: 'Tajawal', color: text);
    return ThemeData(
      fontFamily: 'Tajawal',
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      cardTheme: CardThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        // Flat: a shadow shows through cards tinted with a translucent role.
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: border),
        ),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: background,
        foregroundColor: text,
        titleTextStyle: label.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: accent,
        unselectedLabelColor: mutedText,
        indicatorColor: accent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: card,
        modalBackgroundColor: card,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: cardAlt,
        hintStyle: label.copyWith(color: mutedText),
        border: const OutlineInputBorder(),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(foregroundColor: accent),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardAlt,
        selectedColor: track,
        secondarySelectedColor: track,
        labelStyle: label,
        secondaryLabelStyle: label,
        checkmarkColor: text,
      ),
      switchTheme: SwitchThemeData(trackColor: selected),
      checkboxTheme: CheckboxThemeData(fillColor: selected),
      radioTheme: RadioThemeData(fillColor: selected),
      dividerTheme: DividerThemeData(color: border),
      listTileTheme: ListTileThemeData(textColor: text, iconColor: mutedText),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: track,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        backgroundColor: text,
        contentTextStyle: label.copyWith(color: background),
        actionTextColor: background,
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: card,
        headerForegroundColor: text,
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: card,
        dialBackgroundColor: cardAlt,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: text,
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: label.copyWith(color: background),
      ),
      extensions: [this],
    );
  }

  @override
  AppPalette copyWith({
    Color? background,
    Color? card,
    Color? cardAlt,
    Color? text,
    Color? mutedText,
    Color? accent,
    Color? onAccent,
    Color? track,
    Color? border,
    Color? warning,
    Color? info,
    Color? success,
    Color? danger,
    Color? brown,
    Color? violet,
    Color? yellow,
  }) => AppPalette(
    background: background ?? this.background,
    card: card ?? this.card,
    cardAlt: cardAlt ?? this.cardAlt,
    text: text ?? this.text,
    mutedText: mutedText ?? this.mutedText,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    track: track ?? this.track,
    border: border ?? this.border,
    warning: warning ?? this.warning,
    info: info ?? this.info,
    success: success ?? this.success,
    danger: danger ?? this.danger,
    brown: brown ?? this.brown,
    violet: violet ?? this.violet,
    yellow: yellow ?? this.yellow,
  );
  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardAlt: Color.lerp(cardAlt, other.cardAlt, t)!,
      text: Color.lerp(text, other.text, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      track: Color.lerp(track, other.track, t)!,
      border: Color.lerp(border, other.border, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      info: Color.lerp(info, other.info, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      brown: Color.lerp(brown, other.brown, t)!,
      violet: Color.lerp(violet, other.violet, t)!,
      yellow: Color.lerp(yellow, other.yellow, t)!,
    );
  }
}
