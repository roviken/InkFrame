// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'mobile_language.dart';

Future<void> showMobileLanguagePicker({
  required BuildContext context,
  required String currentPreference,
  required MobileLanguage ui,
  required ValueChanged<String> onSelected,
}) async {
  final current = MobileLanguagePreference.parse(currentPreference);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ui.text('选择语言'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final option in MobileLanguagePreference.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(mobileLanguagePreferenceLabel(option, ui)),
                trailing: option == current
                    ? const Icon(Icons.check, color: Color(0xFF3978F6))
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  onSelected(option.storageValue);
                },
              ),
          ],
        ),
      ),
    ),
  );
}
