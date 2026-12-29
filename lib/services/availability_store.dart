import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_backend.dart';

/// Overrides apply to every service; existing confirmed jobs are unaffected.
class AvailabilityStore {
  static const key = 'provider_availability_overrides';
  static String dayKey(DateTime day) => DateTime(day.year, day.month, day.day).toIso8601String().split('T').first;

  static Map<String, String> read(SharedPreferences prefs) {
    try {
      return Map<String, String>.from(jsonDecode(prefs.getString(key) ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> setDays(Iterable<DateTime> days, String? value) async {
    final prefs = await SharedPreferences.getInstance();
    final overrides = read(prefs);
    for (final day in days) {
      if (value == null) {
        overrides.remove(dayKey(day));
      } else {
        overrides[dayKey(day)] = value;
      }
    }
    if (!await prefs.setString(key, jsonEncode(overrides))) {
      throw StateError('Az elérhetőség mentése sikertelen.');
    }
    await FirebaseBackend.instance.saveProfile({key: jsonEncode(overrides)});
  }

  static int? minutes(String? time) {
    final parts = time?.split(':');
    if (parts == null || parts.length != 2) return null;
    final hour = int.tryParse(parts[0]), minute = int.tryParse(parts[1]);
    if (hour == null || minute == null || hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return hour * 60 + minute;
  }

  static bool contains(String? range, String? start, int duration) {
    if (range == null) return true;
    if (range == 'closed') return false;
    final edges = range.split('–');
    if (edges.length != 2) return false;
    final from = minutes(edges[0]), to = minutes(edges[1]), at = minutes(start);
    return from != null && to != null && at != null && at >= from && at + duration <= to;
  }
}
