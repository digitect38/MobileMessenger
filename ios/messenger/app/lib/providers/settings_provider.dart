import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppTheme {
  final String name;
  final Color seed;
  final Color scaffold;
  final Color appBar;
  final Color foreground;
  final Color myBubble;
  final Color otherBubble;
  final Brightness brightness;

  const AppTheme({
    required this.name,
    required this.seed,
    required this.scaffold,
    required this.appBar,
    required this.foreground,
    required this.myBubble,
    required this.otherBubble,
    this.brightness = Brightness.light,
  });
}

class SettingsProvider extends ChangeNotifier {
  static const _fontFamilyKey = 'font_family';
  static const _fontSizeKey = 'font_size';
  static const _themeKey = 'theme';

  String _fontFamily = 'System Default';
  double _fontSize = 15.0;
  String _themeName = 'Magenta';

  String get fontFamily => _fontFamily;
  double get fontSize => _fontSize;
  String get themeName => _themeName;
  AppTheme get theme => themes.firstWhere(
      (t) => t.name == _themeName,
      orElse: () => themes[0]);

  static const fontFamilies = [
    'System Default',
    'Roboto',
    'Helvetica Neue',
    'Avenir',
    'Avenir Next',
    'Futura',
    'Gill Sans',
    'Palatino',
    'Georgia',
    'Baskerville',
    'Didot',
    'Times New Roman',
    'Courier New',
    'Menlo',
    'American Typewriter',
  ];

  static const fontSizes = {
    'Small': 13.0,
    'Medium': 15.0,
    'Large': 17.0,
    'Extra Large': 19.0,
  };

  static const themes = [
    AppTheme(
      name: 'Magenta',
      seed: Color(0xFFCE93D8),
      scaffold: Color(0xFFF3E5F5),
      appBar: Color(0xFFBA68C8),
      foreground: Colors.white,
      myBubble: Color(0xFFBA68C8),
      otherBubble: Color(0xFFF3E5F5),
    ),
    AppTheme(
      name: 'Blue',
      seed: Color(0xFF64B5F6),
      scaffold: Color(0xFFE3F2FD),
      appBar: Color(0xFF42A5F5),
      foreground: Colors.white,
      myBubble: Color(0xFF42A5F5),
      otherBubble: Color(0xFFE3F2FD),
    ),
    AppTheme(
      name: 'Green',
      seed: Color(0xFF81C784),
      scaffold: Color(0xFFE8F5E9),
      appBar: Color(0xFF66BB6A),
      foreground: Colors.white,
      myBubble: Color(0xFF66BB6A),
      otherBubble: Color(0xFFE8F5E9),
    ),
    AppTheme(
      name: 'Orange',
      seed: Color(0xFFFFB74D),
      scaffold: Color(0xFFFFF3E0),
      appBar: Color(0xFFFFA726),
      foreground: Colors.white,
      myBubble: Color(0xFFFFA726),
      otherBubble: Color(0xFFFFF3E0),
    ),
    AppTheme(
      name: 'Teal',
      seed: Color(0xFF4DB6AC),
      scaffold: Color(0xFFE0F2F1),
      appBar: Color(0xFF26A69A),
      foreground: Colors.white,
      myBubble: Color(0xFF26A69A),
      otherBubble: Color(0xFFE0F2F1),
    ),
    AppTheme(
      name: 'Red',
      seed: Color(0xFFE57373),
      scaffold: Color(0xFFFFEBEE),
      appBar: Color(0xFFEF5350),
      foreground: Colors.white,
      myBubble: Color(0xFFEF5350),
      otherBubble: Color(0xFFFFEBEE),
    ),
    AppTheme(
      name: 'Indigo',
      seed: Color(0xFF7986CB),
      scaffold: Color(0xFFE8EAF6),
      appBar: Color(0xFF5C6BC0),
      foreground: Colors.white,
      myBubble: Color(0xFF5C6BC0),
      otherBubble: Color(0xFFE8EAF6),
    ),
    AppTheme(
      name: 'Dark',
      seed: Color(0xFF90A4AE),
      scaffold: Color(0xFF121212),
      appBar: Color(0xFF1E1E1E),
      foreground: Colors.white,
      myBubble: Color(0xFF37474F),
      otherBubble: Color(0xFF2C2C2C),
      brightness: Brightness.dark,
    ),
  ];

  String get fontSizeLabel =>
      fontSizes.entries
          .firstWhere((e) => e.value == _fontSize,
              orElse: () => const MapEntry('Medium', 15.0))
          .key;

  String? get resolvedFontFamily =>
      _fontFamily == 'System Default' ? null : _fontFamily;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _fontFamily = prefs.getString(_fontFamilyKey) ?? 'System Default';
    _fontSize = prefs.getDouble(_fontSizeKey) ?? 15.0;
    _themeName = prefs.getString(_themeKey) ?? 'Magenta';
    notifyListeners();
  }

  Future<void> setFontFamily(String family) async {
    _fontFamily = family;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_fontFamilyKey, family);
    notifyListeners();
  }

  Future<void> setFontSize(double size) async {
    _fontSize = size;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_fontSizeKey, size);
    notifyListeners();
  }

  Future<void> setTheme(String name) async {
    _themeName = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, name);
    notifyListeners();
  }

  TextTheme buildTextTheme() {
    final family = resolvedFontFamily;
    final isDark = theme.brightness == Brightness.dark;
    final color = isDark ? Colors.white : null;
    return TextTheme(
      bodyLarge: TextStyle(fontSize: _fontSize + 1, fontFamily: family, color: color),
      bodyMedium: TextStyle(fontSize: _fontSize, fontFamily: family, color: color),
      bodySmall: TextStyle(fontSize: _fontSize - 2, fontFamily: family, color: color),
      titleLarge: TextStyle(
          fontSize: _fontSize + 5,
          fontWeight: FontWeight.w600,
          fontFamily: family,
          color: color),
      titleMedium: TextStyle(
          fontSize: _fontSize + 2,
          fontWeight: FontWeight.w500,
          fontFamily: family,
          color: color),
      titleSmall: TextStyle(
          fontSize: _fontSize,
          fontWeight: FontWeight.w500,
          fontFamily: family,
          color: color),
      labelLarge: TextStyle(fontSize: _fontSize, fontFamily: family, color: color),
      labelMedium: TextStyle(fontSize: _fontSize - 2, fontFamily: family, color: color),
      labelSmall: TextStyle(fontSize: _fontSize - 4, fontFamily: family, color: color),
    );
  }
}
