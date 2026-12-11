# Configuración Global y Contrato de API (`/api/v1`)

Este documento detalla dónde se configuran los datos globales de la aplicación y los endpoints consumidos por **Paomar Motor's E.I.R.L.**

---

## 1. Configuración Global (`AppConfig`)

Archivo: `lib/core/config/app_config.dart`

```dart
class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api.paomarmotors.pe/api/v1',
  );

  static const String realtimeBaseUrl = String.fromEnvironment(
    'REALTIME_BASE_URL',
    defaultValue: 'wss://rt.paomarmotors.pe/ws',
  );
}
```

### Cómo cambiar los valores según el entorno

1. **Mediante archivo JSON (recomendado):**
   Crea `.env.json` a partir de `.env.example.json` (no subir `.env.json` a Git) y ejecuta:
   ```bash
   flutter run --dart-define-from-file=.env.json
   ```
2. **Mediante flags en línea de comandos:**
   ```bash
   flutter run \
     --dart-define=API_BASE_URL=http://192.168.1.50:8080/api/v1 \
     --dart-define=REALTIME_BASE_URL=ws://192.168.1.50:8081/ws
   ```

---

## 2. Seguridad y Contexto Operativo

- **Tokens (`access_token`, `refresh_token`):** Se guardan exclusivamente en `flutter_secure_storage` (`lib/core/storage/secure_storage_service.dart`), cifrados con Keystore (Android) y Keychain (iOS).
- **Sucursal y Almacén (`branch_id`, `warehouse_id`):** Se seleccionan tras iniciar sesión y se persisten en almacenamiento seguro; todas las operaciones de inventario, POS y taller exigen este contexto.
- **Idempotencia:** `DioClient` inyecta automáticamente el header `Idempotency-Key` (UUIDv4) en toda petición `POST`, `PUT` y `PATCH`.

---

## 3. Endpoints Consumidos (`/api/v1`)

### Autenticación y Tiempo Real (`lib/features/auth/data/auth_repository.dart`)
- `POST /auth/mobile/login` — Inicio de sesión móvil con `username`, `password`, `device_name`.
- `POST /auth/mobile/refresh` — Renovación automática de tokens (ejecutado por `DioClient` ante `401`).
- `GET /auth/me` — Datos del usuario autenticado y permisos.
- `POST /auth/logout` — Cierre de sesión (`204 No Content`).
- `POST /realtime/token` — Token efímero (30s) para conexión al worker Go (WebSocket/SSE).

### Inventario y Reconocimiento (`lib/features/inventory/data/inventory_repository.dart`)
- `GET /inventory/search?branch_id&warehouse_id&q` — Búsqueda en tiempo real (debounce `150ms`).
- `GET /inventory/resolve-code?branch_id&warehouse_id&code` — Resolución exacta de código de barras u OEM/SKU.
- `POST /inventory/recognize-image` — Reconocimiento visual por foto (`multipart/form-data`), devuelve Top 3 candidatos.
- `POST /inventory/counts` — Crea sesión de conteo físico.
- `POST /inventory/counts/{count_id}/items` — Registra ítem contado y ubicación en anaquel (encolado en SQLite si no hay red).
- `POST /inventory/counts/{count_id}/finalize` — Cierra el conteo y genera ajustes atómicos en Kardex.

### Ventas Rápidas POS y Caja (`lib/features/pos/data/pos_repository.dart`)
- `GET /cash-register/status?branch_id` — Verifica si el turno de caja está abierto antes de emitir.
- `GET /customers/search?q` — Búsqueda rápida por DNI, RUC, nombre o placa.
- `POST /sales/pos` — Emisión de Boleta (`03`), Factura (`01`) o Nota de Venta con `idempotency_key`. Maneja `409 Conflict` (`CashSessionClosed`, `InsufficientStock`).
- `GET /sales/{sale_id}/ticket?format=pdf|escpos` — Descarga comprobante PDF (WhatsApp) o ticket térmico 80mm.

### Taller (`lib/features/workshop/data/workshop_repository.dart`)
- `POST /workshop/vouchers` — Emisión de Vale de Consumo en bahía sin doble descuento.
