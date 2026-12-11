import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';
import '../storage/secure_storage_service.dart';
import 'api_exception.dart';

/// Cliente HTTP centralizado con:
/// - Inyección automática de `Authorization: Bearer <token>`
/// - Renovación transparente de sesión (`POST /auth/mobile/refresh`)
/// - Inyección automática de `Idempotency-Key` (UUIDv4) en escrituras
class DioClient {
  DioClient({
    required SecureStorageService storage,
    required void Function() onSessionExpired,
  })  : _storage = storage,
        _onSessionExpired = onSessionExpired,
        dio = Dio(
          BaseOptions(
            baseUrl: AppConfig.apiBaseUrl,
            connectTimeout: AppConfig.connectTimeout,
            receiveTimeout: AppConfig.receiveTimeout,
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
          ),
        ) {
    dio.interceptors.add(_PaomarInterceptor(
      dio: dio,
      storage: _storage,
      onSessionExpired: _onSessionExpired,
    ));
  }

  final SecureStorageService _storage;
  final void Function() _onSessionExpired;
  final Dio dio;

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      return await dio.get<T>(
        path,
        queryParameters: queryParameters,
        options: options,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    String? idempotencyKey,
  }) async {
    try {
      final mergedOptions = (options ?? Options()).copyWith(
        headers: {
          ...?options?.headers,
          if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
        },
      );
      return await dio.post<T>(
        path,
        data: data,
        queryParameters: queryParameters,
        options: mergedOptions,
      );
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}

class _PaomarInterceptor extends QueuedInterceptor {
  _PaomarInterceptor({
    required this.dio,
    required this.storage,
    required this.onSessionExpired,
  });

  final Dio dio;
  final SecureStorageService storage;
  final void Function() onSessionExpired;
  final _uuid = const Uuid();

  static const _writeMethods = {'POST', 'PUT', 'PATCH'};

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final isAuthEndpoint = options.path.contains('/auth/mobile/login') ||
        options.path.contains('/auth/mobile/refresh');

    if (!isAuthEndpoint) {
      final token = await storage.getAccessToken();
      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }

    // Inyectar Idempotency-Key (UUIDv4) en toda operación de escritura si no viene definida.
    if (_writeMethods.contains(options.method.toUpperCase()) &&
        !isAuthEndpoint &&
        !options.headers.containsKey('Idempotency-Key')) {
      options.headers['Idempotency-Key'] = _uuid.v4();
    }

    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final status = err.response?.statusCode;
    final isAuthEndpoint = err.requestOptions.path.contains('/auth/mobile/login') ||
        err.requestOptions.path.contains('/auth/mobile/refresh');
    final alreadyRetried = err.requestOptions.extra['_retried'] == true;

    if (status == 401 && !isAuthEndpoint && !alreadyRetried) {
      final refreshToken = await storage.getRefreshToken();
      if (refreshToken == null || refreshToken.isEmpty) {
        onSessionExpired();
        return handler.next(err);
      }

      try {
        final refreshDio = Dio(BaseOptions(baseUrl: AppConfig.apiBaseUrl));
        final response = await refreshDio.post<Map<String, dynamic>>(
          '/auth/mobile/refresh',
          data: {'refresh_token': refreshToken},
        );
        final body = response.data;
        final newAccess = body?['access_token']?.toString();
        final newRefresh = body?['refresh_token']?.toString();

        if (newAccess != null && newRefresh != null) {
          await storage.saveTokens(
            accessToken: newAccess,
            refreshToken: newRefresh,
          );

          final retryOptions = err.requestOptions;
          retryOptions.headers['Authorization'] = 'Bearer $newAccess';
          retryOptions.extra['_retried'] = true;

          final retryResponse = await dio.fetch<dynamic>(retryOptions);
          return handler.resolve(retryResponse);
        }
      } catch (_) {
        await storage.clearAll();
        onSessionExpired();
      }
    }

    handler.next(err);
  }
}

/// Callback global para notificar expiración de sesión desde DioClient hacia AuthNotifier.
final sessionExpiredCallbackProvider = StateProvider<void Function()>((ref) {
  return () {};
});

final dioClientProvider = Provider<DioClient>((ref) {
  final storage = ref.watch(secureStorageProvider);
  final onExpired = ref.watch(sessionExpiredCallbackProvider);
  return DioClient(storage: storage, onSessionExpired: onExpired);
});
