import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backdrop.dart';
import 'mij_icons.dart';

export 'mij_icons.dart';

/// One of MijWiz's colour themes.
class MijTheme {
  const MijTheme({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.bg,
    required this.surface,
    required this.accent,
    required this.onAccent,
    required this.text,
    required this.muted,
    required this.isDark,
    this.iconStyle = MijIconStyle.rounded,
    this.buttonRadius = 999,
    this.cardRadius = 12,
    this.palette = const [],
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final Color bg;
  final Color surface;
  final Color accent;
  final Color onAccent;
  final Color text;
  final Color muted;
  final bool isDark;

  /// How icons are drawn in this theme (rounded, outlined, sharp or filled).
  final MijIconStyle iconStyle;

  /// Corner radius of buttons (999 = capsule) and of cards and tiles.
  final double buttonRadius;
  final double cardRadius;

  /// Colours for category cards; each category keeps its place in the list.
  final List<Color> palette;
}

/// Gives every widget the current MijTheme (context.mij).
class MijThemeExt extends ThemeExtension<MijThemeExt> {
  const MijThemeExt(this.theme);

  final MijTheme theme;

  @override
  MijThemeExt copyWith({MijTheme? theme}) => MijThemeExt(theme ?? this.theme);

  @override
  MijThemeExt lerp(covariant ThemeExtension<MijThemeExt>? other, double t) =>
      t < 0.5 || other is! MijThemeExt ? this : other;
}

const List<MijTheme> mijThemes = [
  MijTheme(
    id: 'mahragan',
    nameAr: 'مهرجان',
    nameEn: 'Mahragan',
    bg: Color(0xFF0B0B0B),
    surface: Color(0xFF1C1C1C),
    accent: Color(0xFFC6F432),
    onAccent: Color(0xFF0B0B0B),
    text: Color(0xFFFFFFFF),
    muted: Color(0xFF9A9A9A),
    isDark: true,
    iconStyle: MijIconStyle.filled,
    buttonRadius: 999,
    cardRadius: 8,
    palette: [Color(0xFF9B2226), Color(0xFF1E3A8A), Color(0xFF5B21B6), Color(0xFF0F766E), Color(0xFFA14A0B), Color(0xFF9D174D), Color(0xFF166534), Color(0xFF6B3A1F), Color(0xFF334155), Color(0xFF3730A3), Color(0xFF5F6B12), Color(0xFF0E6E85)],
  ),
  MijTheme(
    id: 'tarab',
    nameAr: 'ليل الطرب',
    nameEn: 'Tarab night',
    bg: Color(0xFF0E1320),
    surface: Color(0xFF1A2133),
    accent: Color(0xFFD4A64A),
    onAccent: Color(0xFF0E1320),
    text: Color(0xFFF3EAD7),
    muted: Color(0xFF9AA3B5),
    isDark: true,
    iconStyle: MijIconStyle.outlined,
    buttonRadius: 14,
    cardRadius: 14,
    palette: [Color(0xFF1E2F5C), Color(0xFF6B4A12), Color(0xFF3B2C5E), Color(0xFF7A3B2E), Color(0xFF164B5E), Color(0xFF5E4B1E), Color(0xFF2B3F73), Color(0xFF6E2B45), Color(0xFF234D3F), Color(0xFF4A3F7A), Color(0xFF7A5520), Color(0xFF33415C)],
  ),
  MijTheme(
    id: 'oud',
    nameAr: 'خشب العود',
    nameEn: 'Oud wood',
    bg: Color(0xFF2A1D16),
    surface: Color(0xFF3A2A20),
    accent: Color(0xFFC8763A),
    onAccent: Color(0xFF1A1009),
    text: Color(0xFFF5E6D3),
    muted: Color(0xFFB49A85),
    isDark: true,
    iconStyle: MijIconStyle.rounded,
    buttonRadius: 10,
    cardRadius: 10,
    palette: [Color(0xFF6B3A1F), Color(0xFF8A4B22), Color(0xFF4E3524), Color(0xFF7A5A2E), Color(0xFF5C2E1F), Color(0xFF3F4A2A), Color(0xFF8C5A3C), Color(0xFF5A4632), Color(0xFF6E2F2F), Color(0xFF4A3B5C), Color(0xFF7B6330), Color(0xFF3E3A33)],
  ),
  MijTheme(
    id: 'andalus',
    nameAr: 'أندلس',
    nameEn: 'Andalus',
    bg: Color(0xFFF4EEE3),
    surface: Color(0xFFFFFFFF),
    accent: Color(0xFF1F7A72),
    onAccent: Color(0xFFFFFFFF),
    text: Color(0xFF2B2420),
    muted: Color(0xFF6F645B),
    isDark: false,
    iconStyle: MijIconStyle.sharp,
    buttonRadius: 4,
    cardRadius: 3,
    palette: [Color(0xFF1F7A72), Color(0xFFB5533C), Color(0xFF2E4A8C), Color(0xFF8C6D1F), Color(0xFF6B3F6E), Color(0xFF2F6E4F), Color(0xFFA2463E), Color(0xFF35607A), Color(0xFF7A5A2E), Color(0xFF4F5B2A), Color(0xFF8A3F5A), Color(0xFF3E4E6B)],
  ),
  MijTheme(
    id: 'dusk',
    nameAr: 'غروب الصحراء',
    nameEn: 'Desert dusk',
    bg: Color(0xFF2B1B2E),
    surface: Color(0xFF3D2840),
    accent: Color(0xFFE89A7A),
    onAccent: Color(0xFF2B1B2E),
    text: Color(0xFFF7E7DC),
    muted: Color(0xFFB9A0B5),
    isDark: true,
    iconStyle: MijIconStyle.outlined,
    buttonRadius: 20,
    cardRadius: 16,
    palette: [Color(0xFF6B3E6E), Color(0xFFB0603F), Color(0xFF8A4A6E), Color(0xFF4E3A7A), Color(0xFFA0524A), Color(0xFF7A5A8C), Color(0xFF5E2E4A), Color(0xFF9C6B4A), Color(0xFF3F3A6B), Color(0xFF8C4A5A), Color(0xFF6E4E7A), Color(0xFFA8704E)],
  ),
  MijTheme(
    id: 'calm',
    nameAr: 'ليل هادي',
    nameEn: 'Calm night',
    bg: Color(0xFF121518),
    surface: Color(0xFF1E2329),
    accent: Color(0xFF8CC4B0),
    onAccent: Color(0xFF0F1614),
    text: Color(0xFFE9EDF0),
    muted: Color(0xFF9AA5AD),
    isDark: true,
    iconStyle: MijIconStyle.rounded,
    buttonRadius: 16,
    cardRadius: 14,
    palette: [Color(0xFF2F5D55), Color(0xFF3B4F6B), Color(0xFF5B4A6E), Color(0xFF6B5A3A), Color(0xFF3E5F3F), Color(0xFF6A3F48), Color(0xFF2E5568), Color(0xFF55603A), Color(0xFF4A4F66), Color(0xFF6B4F3A), Color(0xFF3A5A5A), Color(0xFF584366)],
  ),
  MijTheme(
    id: 'morning',
    nameAr: 'صباح هادي',
    nameEn: 'Calm morning',
    bg: Color(0xFFF4F2EE),
    surface: Color(0xFFFFFFFF),
    accent: Color(0xFF3A6774),
    onAccent: Color(0xFFFFFFFF),
    text: Color(0xFF1F2529),
    muted: Color(0xFF5F676D),
    isDark: false,
    iconStyle: MijIconStyle.outlined,
    buttonRadius: 12,
    cardRadius: 12,
    palette: [Color(0xFF3A6774), Color(0xFF7A5A3A), Color(0xFF4E6B4A), Color(0xFF6B4E6E), Color(0xFF2F5F8A), Color(0xFF8A4E4A), Color(0xFF4A6B6B), Color(0xFF6B6A3A), Color(0xFF56507A), Color(0xFF7A4A62), Color(0xFF3E6B57), Color(0xFF6B5A4E)],
  ),
  MijTheme(
    id: 'nineties',
    nameAr: 'تسعينات',
    nameEn: 'Nineties',
    bg: Color(0xFF1A1033),
    surface: Color(0xFF2A1C4E),
    accent: Color(0xFFFFD23F),
    onAccent: Color(0xFF1A1033),
    text: Color(0xFFFFF5FC),
    muted: Color(0xFFB9ABDB),
    isDark: true,
    iconStyle: MijIconStyle.filled,
    buttonRadius: 6,
    cardRadius: 6,
    palette: [Color(0xFFC2185B), Color(0xFF00727D), Color(0xFF6A1B9A), Color(0xFFAD5A00), Color(0xFF2E7D32), Color(0xFF283593), Color(0xFFAD1457), Color(0xFF00695C), Color(0xFF7B1FA2), Color(0xFFBF360C), Color(0xFF4A7A28), Color(0xFF1565C0)],
  ),
];


/// The themes to offer (the holiday theme was removed in 3.2).
List<MijTheme> get availableThemes => mijThemes;

class ThemeController extends ChangeNotifier {
  static const _key = 'theme_id';
  static const _kBefore = 'theme_before_holiday';
  MijTheme _theme = mijThemes.first;
  SharedPreferences? _prefs;

  MijTheme get theme => _theme;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final p = _prefs!;
    var id = p.getString(_key);
    if (id == 'holiday') {
      // The holiday theme is gone: back to the theme from before it.
      id = p.getString(_kBefore) ?? mijThemes.first.id;
      await p.setString(_key, id);
    }
    _theme = availableThemes.firstWhere((t) => t.id == id, orElse: () => mijThemes.first);
    MijIcons.style = _theme.iconStyle;
  }

  /// After restoring a backup.
  Future<void> reload() async {
    await load();
    notifyListeners();
    MijIcons.refreshAll();
  }

  void select(MijTheme t) {
    _theme = t;
    MijIcons.style = t.iconStyle;
    _prefs?.setString(_key, t.id);
    notifyListeners();
    MijIcons.refreshAll();
  }
}

TextTheme _arabicTextTheme(TextTheme base) {
  try {
    return GoogleFonts.getTextTheme('IBM Plex Sans Arabic', base);
  } catch (_) {
    return base;
  }
}

ThemeData buildThemeData(MijTheme t) {
  final brightness = t.isDark ? Brightness.dark : Brightness.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: t.accent,
    onPrimary: t.onAccent,
    secondary: t.accent,
    onSecondary: t.onAccent,
    error: const Color(0xFFE5484D),
    onError: Colors.white,
    surface: t.bg,
    onSurface: t.text,
    surfaceContainerHighest: t.surface,
    onSurfaceVariant: t.muted,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final textTheme = _arabicTextTheme(base.textTheme).apply(bodyColor: t.text, displayColor: t.text);
  final btnShape = t.buttonRadius >= 999
      ? const StadiumBorder()
      : RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius));
  return base.copyWith(
    extensions: [MijThemeExt(t)],
    // Pages are transparent: each page sits on the theme's backdrop (colour
    // and drawings), added by the page transition below.
    scaffoldBackgroundColor: Colors.transparent,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: BackdropPageTransitions(ZoomPageTransitionsBuilder()),
    }),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: btnShape)),
    elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(shape: btnShape)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: btnShape, side: BorderSide(color: t.accent, width: 1.5))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: btnShape)),
    cardTheme: CardThemeData(
        color: t.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.cardRadius))),
    chipTheme: ChipThemeData(
        shape: t.buttonRadius >= 999
            ? const StadiumBorder()
            : RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.buttonRadius))),
    canvasColor: t.bg,
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: t.bg,
      foregroundColor: t.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: t.text),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: t.bg,
      indicatorColor: t.accent.withAlpha(46),
      height: 64,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(color: states.contains(WidgetState.selected) ? t.accent : t.muted),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          color: states.contains(WidgetState.selected) ? t.accent : t.muted,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(iconColor: t.muted, textColor: t.text),
    iconTheme: IconThemeData(color: t.text),
    dividerColor: t.surface,
    sliderTheme: SliderThemeData(
      activeTrackColor: t.accent,
      inactiveTrackColor: t.surface,
      thumbColor: t.accent,
      overlayColor: t.accent.withAlpha(40),
      trackHeight: 3,
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: t.surface, modalBackgroundColor: t.surface),
    dialogTheme: DialogThemeData(backgroundColor: t.surface),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.surface,
      contentTextStyle: TextStyle(color: t.text),
      // The default action colour vanished on light and purple themes.
      actionTextColor: t.accent,
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surface,
      hintStyle: TextStyle(color: t.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.accent),
    popupMenuTheme: PopupMenuThemeData(color: t.surface),
  );
}

extension MijThemeContext on BuildContext {
  MijTheme get mij {
    return Theme.of(this).extension<MijThemeExt>()?.theme ?? mijThemes.first;
  }
}
