import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LanguageProvider extends ChangeNotifier {
  static const String _languageKey = 'language_code';

  Locale _currentLocale = const Locale('en');

  LanguageProvider() {
    _loadLanguage();
  }

  // Getters
  Locale get currentLocale => _currentLocale;
  String get currentLanguageCode => _currentLocale.languageCode;
  String get currentLanguageName {
    switch (_currentLocale.languageCode) {
      case 'en':
        return 'English';
      case 'sw':
        return 'Kiswahili';
      default:
        return 'English';
    }
  }

  // Available locales
  List<Locale> get supportedLocales => [
    const Locale('en'),
    const Locale('sw'),
  ];

  // Get language name by code
  String getLanguageName(String code) {
    switch (code) {
      case 'en':
        return 'English';
      case 'sw':
        return 'Kiswahili';
      default:
        return 'English';
    }
  }

  // Load language from SharedPreferences
  Future<void> _loadLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final languageCode = prefs.getString(_languageKey) ?? 'en';
      _currentLocale = Locale(languageCode);
      notifyListeners();
    } catch (e) {
      debugPrint('Error loading language: $e');
    }
  }

  // Save language to SharedPreferences
  Future<void> _saveLanguage(String languageCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_languageKey, languageCode);
    } catch (e) {
      debugPrint('Error saving language: $e');
    }
  }

  // Change language
  Future<void> changeLanguage(BuildContext context, String languageCode) async {
    if (_currentLocale.languageCode != languageCode) {
      _currentLocale = Locale(languageCode);
      await _saveLanguage(languageCode);

      // Update EasyLocalization context
      await context.setLocale(_currentLocale);

      notifyListeners();
    }
  }

  // Change language by locale
  Future<void> changeLocale(BuildContext context, Locale locale) async {
    if (_currentLocale != locale) {
      _currentLocale = locale;
      await _saveLanguage(locale.languageCode);

      // Update EasyLocalization context
      await context.setLocale(_currentLocale);

      notifyListeners();
    }
  }

  // Toggle between English and Swahili
  Future<void> toggleLanguage(BuildContext context) async {
    final newLanguageCode = _currentLocale.languageCode == 'en' ? 'sw' : 'en';
    await changeLanguage(context, newLanguageCode);
  }

  // Check if locale is supported
  bool isLocaleSupported(Locale locale) {
    return supportedLocales.any((supportedLocale) =>
    supportedLocale.languageCode == locale.languageCode);
  }
}