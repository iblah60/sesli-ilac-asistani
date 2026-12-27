import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

const _kDataKeyV2 = 'ilac_takip_data_v2';
const _kDataKeyV1 = 'ilac_takip_data_v1';

class Storage {
  static Future<AppData> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kDataKeyV2) ?? prefs.getString(_kDataKeyV1);
    if (raw == null || raw.isEmpty) {
      return AppData(medications: const [], taken: const {});
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final data = AppData.fromJson(decoded);
        if (prefs.getString(_kDataKeyV2) == null) {
          await save(data); // v1 verisini v2'ye taşı
        }
        return data;
      }
    } catch (_) {
      // Bozuk veri varsa boş başlat
    }
    return AppData(medications: const [], taken: const {});
  }

  static Future<void> save(AppData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDataKeyV2, jsonEncode(data.toJson()));
  }
}
