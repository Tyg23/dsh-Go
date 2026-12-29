import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Device-local only: never a host setting or part of a conversation.
class GuangyuPrefs {
  const GuangyuPrefs({this.endpoint = '', this.enabled = false, this.preset, this.aspect, this.negative = ''});

  static const _key = 'guangyu.image.v1';
  final String endpoint;
  final bool enabled;
  final String? preset;
  final String? aspect;
  final String negative;

  static Future<GuangyuPrefs> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return const GuangyuPrefs();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return GuangyuPrefs(
      endpoint: data['endpoint'] as String,
      enabled: data['enabled'] as bool,
      preset: data['preset'] as String?,
      aspect: data['aspect'] as String?,
      negative: data['negative'] as String,
    );
  }

  Future<bool> save() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setString(_key, jsonEncode({
      'endpoint': endpoint,
      'enabled': enabled,
      'preset': preset,
      'aspect': aspect,
      'negative': negative,
    }));
  }
}
