import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/theme_provider.dart';
import 'app_palette.dart';

// Preserve the original Material defaults underneath the custom dark reader.
final readerTheme = ThemeData(
  fontFamily: 'Tajawal',
  primaryColor: const Color(0xFF008080),
  colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF008080)),
  useMaterial3: true,
  snackBarTheme: const SnackBarThemeData(
    behavior: SnackBarBehavior.floating,
    insetPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
  ),
);
final appLightTheme = AppPalette.lightTheme();
final appDarkTheme = AppPalette.darkTheme();

class ReaderSurface extends StatelessWidget {
  const ReaderSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light.copyWith(
      systemNavigationBarColor: AppPalette.dark.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
    child: Theme(data: readerTheme, child: child),
  );
}

/// Re-enter the selected theme below a captured reader Theme.
class AppThemed extends StatelessWidget {
  const AppThemed({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mode = context.watch<ThemeProvider?>()?.mode ?? ThemeMode.dark;
    final dark =
        mode == ThemeMode.dark ||
        (mode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Theme(data: dark ? appDarkTheme : appLightTheme, child: child),
    );
  }
}
