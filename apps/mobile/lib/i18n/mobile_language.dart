import 'dart:ui';

import 'mobile_messages.dart';

/// User-facing language preference, including follow-system.
enum MobileLanguagePreference {
  system('system'),
  simplified('zh-Hans'),
  english('en'),
  japanese('ja');

  const MobileLanguagePreference(this.storageValue);
  final String storageValue;

  static MobileLanguagePreference parse(Object? raw) {
    final tag = raw?.toString().trim() ?? '';
    if (tag.isEmpty || tag == 'system') return system;
    for (final value in values) {
      if (value.storageValue == tag) return value;
    }
    if (tag == 'zh' || tag == 'zh-CN' || tag == 'zh_CN' || tag == 'zh-Hans') {
      return simplified;
    }
    if (tag.startsWith('en')) return english;
    if (tag.startsWith('ja')) return japanese;
    return system;
  }
}

/// Resolved UI language. Chinese source strings are the message keys.
enum MobileLanguage {
  simplified(
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    '简体中文',
  ),
  english(Locale('en'), 'English'),
  japanese(Locale('ja'), '日本語');

  const MobileLanguage(this.locale, this.nativeName);
  final Locale locale;
  final String nativeName;

  static const supportedLocales = <Locale>[
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    Locale('zh', 'CN'),
    Locale('en'),
    Locale('ja'),
  ];

  static MobileLanguage resolveSystem(Iterable<Locale> locales) {
    for (final locale in locales) {
      final code = locale.languageCode.toLowerCase();
      final script = locale.scriptCode?.toLowerCase();
      final country = locale.countryCode?.toUpperCase();
      if (code == 'zh') {
        if (script == 'hant' ||
            country == 'TW' ||
            country == 'HK' ||
            country == 'MO') {
          continue;
        }
        return simplified;
      }
      if (code == 'ja') return japanese;
      if (code == 'en') return english;
    }
    return english;
  }

  static MobileLanguage resolve(
    Object? preference,
    Iterable<Locale> systemLocales,
  ) {
    switch (MobileLanguagePreference.parse(preference)) {
      case MobileLanguagePreference.simplified:
        return simplified;
      case MobileLanguagePreference.english:
        return english;
      case MobileLanguagePreference.japanese:
        return japanese;
      case MobileLanguagePreference.system:
        return resolveSystem(systemLocales);
    }
  }

  String text(String key, [Object? first, Object? second]) {
    final row = mobileMessages[key];
    final template =
        this == simplified || row == null ? key : row[this == english ? 0 : 1];
    return template
        .replaceAll('{0}', '${first ?? ''}')
        .replaceAll('{1}', '${second ?? ''}');
  }
}

String mobileLanguagePreferenceLabel(
  MobileLanguagePreference preference,
  MobileLanguage ui,
) {
  switch (preference) {
    case MobileLanguagePreference.system:
      return ui.text('跟随系统');
    case MobileLanguagePreference.simplified:
      return MobileLanguage.simplified.nativeName;
    case MobileLanguagePreference.english:
      return MobileLanguage.english.nativeName;
    case MobileLanguagePreference.japanese:
      return MobileLanguage.japanese.nativeName;
  }
}
