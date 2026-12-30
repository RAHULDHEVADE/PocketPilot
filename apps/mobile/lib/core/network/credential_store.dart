import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'pilot.device.v1';
  final FlutterSecureStorage _storage;

  Future<({String token, String origin})?> read() async {
    final data = await _storage.read(key: _key);
    if (data == null) return null;
    final record = jsonDecode(data);
    return (
      origin: record['origin'] as String,
      token: record['token'] as String,
    );
  }

  Future<void> save({required String token, required String origin}) => _storage
      .write(key: _key, value: jsonEncode({'origin': origin, 'token': token}));
  Future<void> forget() => _storage.delete(key: _key);
  Future<String?> preferences() => _storage.read(key: 'pilot.preferences');
  Future<void> writePreferences(String json) =>
      _storage.write(key: 'pilot.preferences', value: json);
}
