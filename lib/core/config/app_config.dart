/// Configuración global de endpoints de Paomar Motor's E.I.R.L.
class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://paomar.macrocompany.net.pe/api/v1',
  );

  static const String realtimeBaseUrl = String.fromEnvironment(
    'REALTIME_BASE_URL',
    defaultValue: 'wss://paomar.macrocompany.net.pe/ws',
  );

  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration receiveTimeout = Duration(seconds: 25);
}
