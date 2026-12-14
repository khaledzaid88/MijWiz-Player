import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  ),
];

/// The holiday theme: Christmas and New Year, from 1 December to 15 January.
const MijTheme holidayTheme = MijTheme(
  id: 'holiday',
  nameAr: 'الأعياد',
  nameEn: 'Holidays',
  bg: Color(0xFF0A2B1E),
  surface: Color(0xFF123D2C),
  accent: Color(0xFFF6C445),
  onAccent: Color(0xFF0A2B1E),
  text: Color(0xFFFFF7E8),
  muted: Color(0xFFA9C4B4),
  isDark: true,
);

/// 1 December to 15 January.
bool inHolidaySeason([DateTime? now]) {
  final d = now ?? DateTime.now();
  return d.month == 12 || (d.month == 1 && d.day <= 15);
}

/// The themes to offer now (the holiday one only in its season).
List<MijTheme> get availableThemes => inHolidaySeason() ? [holidayTheme, ...mijThemes] : mijThemes;

class ThemeController extends ChangeNotifier {
  static const _key = 'theme_id';
  static const _kBefore = 'theme_before_holiday';
  static const _kAutoPrefix = 'holiday_auto_';
  MijTheme _theme = mijThemes.first;
  SharedPreferences? _prefs;

  MijTheme get theme => _theme;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final p = _prefs!;
    var id = p.getString(_key);
    final now = DateTime.now();
    if (inHolidaySeason(now)) {
      // Once a season, switch to the holiday theme; the listener can switch back.
      final season = now.month == 12 ? now.year : now.year - 1;
      if (!(p.getBool('$_kAutoPrefix$season') ?? false)) {
        await p.setBool('$_kAutoPrefix$season', true);
        if (id != holidayTheme.id) await p.setString(_kBefore, id ?? mijThemes.first.id);
        id = holidayTheme.id;
        await p.setString(_key, id);
      }
    } else if (id == holidayTheme.id) {
      // The season is over: back to the theme from before.
      id = p.getString(_kBefore);
      await p.setString(_key, id ?? mijThemes.first.id);
    }
    _theme = availableThemes.firstWhere((t) => t.id == id, orElse: () => mijThemes.first);
  }

  bool get isHoliday => _theme.id == holidayTheme.id;

  /// After restoring a backup.
  Future<void> reload() async {
    await load();
    notifyListeners();
  }

  void select(MijTheme t) {
    _theme = t;
    _prefs?.setString(_key, t.id);
    notifyListeners();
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
  return base.copyWith(
    scaffoldBackgroundColor: t.bg,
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
    final t = Theme.of(this);
    return mijThemes.firstWhere(
      (m) => m.accent == t.colorScheme.primary && m.bg == t.scaffoldBackgroundColor,
      orElse: () => mijThemes.first,
    );
  }
}
