import 'dart:convert';

import 'package:gmw_mobile/core/storage/app_text_store.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';

/// Cross-platform persistence for saved [CustomArea] entries (atomic JSON file
/// on Android/iOS/desktop, `window.localStorage` on Web).
class CustomAreaStorage {
  CustomAreaStorage({AppTextStore? textStore})
    : _textStore = textStore ?? AppTextStore();

  static const String fileName = 'gmw_custom_areas.json';
  final AppTextStore _textStore;

  Future<List<CustomArea>> loadAll() async {
    try {
      final raw = await _textStore.read(fileName);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List<Object?>) return const [];
      final out = <CustomArea>[];
      for (final item in decoded) {
        if (item is Map<String, Object?>) {
          try {
            out.add(CustomArea.fromJson(item));
          } catch (_) {
            // Skip corrupted legacy item without breaking other saved areas.
          }
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveAll(List<CustomArea> areas) async {
    try {
      final payload = jsonEncode([for (final a in areas) a.toJson()]);
      await _textStore.write(fileName, payload, atomic: true);
    } catch (_) {
      // Ignore write errors in restricted storage environments.
    }
  }
}
