import 'package:dio/dio.dart';

/// Error normalizado del backend (RFC 7807 / JSON Laravel-Rust).
class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.code,
    this.details,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final Map<String, dynamic>? details;

  bool get isCashSessionClosed =>
      statusCode == 409 && code == 'CashSessionClosed';

  bool get isInsufficientStock =>
      statusCode == 409 && code == 'InsufficientStock';

  bool get isNetworkError => statusCode == null;

  factory ApiException.fromDio(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;

    if (data is Map<String, dynamic>) {
      final code = (data['code'] ?? data['error_code'] ?? data['type'])?.toString();
      final detail = (data['detail'] ?? data['message'] ?? data['title'])?.toString();

      if (status == 409 && code == 'CashSessionClosed') {
        return ApiException(
          statusCode: status,
          code: 'CashSessionClosed',
          message: 'El turno de caja está cerrado. Abre caja antes de emitir comprobantes.',
          details: data,
        );
      }
      if (status == 409 && code == 'InsufficientStock') {
        return ApiException(
          statusCode: status,
          code: 'InsufficientStock',
          message: detail ?? 'Stock insuficiente en el almacén seleccionado.',
          details: data,
        );
      }

      return ApiException(
        statusCode: status,
        code: code,
        message: detail ?? 'Error del servidor ($status).',
        details: data,
      );
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiException(
          message: 'Tiempo de espera agotado. Verifica tu conexión Wi-Fi.',
        );
      case DioExceptionType.connectionError:
        return const ApiException(
          message: 'Sin conexión al servidor. Los escaneos de inventario se guardarán localmente.',
        );
      default:
        return ApiException(
          statusCode: status,
          message: e.message ?? 'Error inesperado de comunicación.',
        );
    }
  }

  @override
  String toString() => message;
}
