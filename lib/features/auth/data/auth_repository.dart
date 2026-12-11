import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../domain/auth_models.dart';

class AuthRepository {
  AuthRepository(this._client);

  final DioClient _client;

  Future<({String accessToken, String refreshToken, int expiresIn, AuthUser user})>
      login({
    required String username,
    required String password,
    required String deviceName,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/auth/mobile/login',
      data: {
        'username': username,
        'password': password,
        'device_name': deviceName,
      },
    );
    final data = response.data!;
    return (
      accessToken: data['access_token'].toString(),
      refreshToken: data['refresh_token'].toString(),
      expiresIn: (data['expires_in'] as num?)?.toInt() ?? 3600,
      user: AuthUser.fromJson(data['user'] as Map<String, dynamic>),
    );
  }

  Future<AuthUser> me() async {
    final response = await _client.get<Map<String, dynamic>>('/auth/me');
    return AuthUser.fromJson(response.data!);
  }

  Future<void> logout() async {
    await _client.post<void>('/auth/logout');
  }

  /// Obtiene token efímero (30s) para conectar al worker Go (WebSocket/SSE).
  Future<({String token, int expiresIn})> fetchRealtimeToken() async {
    final response =
        await _client.post<Map<String, dynamic>>('/realtime/token');
    final data = response.data!;
    return (
      token: data['token'].toString(),
      expiresIn: (data['expires_in'] as num?)?.toInt() ?? 30,
    );
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(dioClientProvider));
});
