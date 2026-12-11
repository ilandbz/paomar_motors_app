# Paomar Motor's E.I.R.L. — Aplicación Móvil ERP, POS e Inventario

Aplicación móvil oficial en **Flutter** para **Paomar Motor's E.I.R.L.** (lubricantes, repuestos originales/alternativos y taller automotriz en Perú), integrada con el backend `/api/v1` (Laravel / Rust) y el worker en tiempo real en Go (WebSocket/SSE).

---

## Características Principales

- **Escáner Unificado (`ProductVisionScanner`):** Código de barras/QR con linterna, zoom, anti-rebote (`1.2s`) y **Modo Ráfaga**; lectura **OCR** de etiquetas OEM/SKU sin código de barras; y **Reconocimiento Visual por Foto** (Top 3 candidatos).
- **Inventariado y Conteo Físico Offline:** Cola local SQLite (`drift`) para zonas sin Wi-Fi en almacén con sincronización automática al recuperar red.
- **Venta Rápida POS Móvil:** Validación de turno de caja abierto, cálculo tributario exacto con `Decimal` (`Gravado10` 18%, `ExoneradoAmazonia20` 0%, `Inafecto30` 0%), emisión de Boleta (`03`), Factura (`01`) y Nota de Venta con `Idempotency-Key`, compartir PDF por WhatsApp e impresión térmica 80mm Bluetooth.
- **Vales de Consumo de Taller:** Emisión rápida en bahía sin doble descuento de stock.
- **Identidad Corporativa:** Modo Oscuro de Taller (predeterminado) y Modo Claro de Mostrador.

---

## Requisitos Previos

- **Flutter SDK:** `>= 3.22.0` (probado en `3.50.1`, Dart `>= 3.4.0`).
- **Android:** Android Studio / SDK Platform 34+ (para cámara, ML Kit y Bluetooth 12+).
- **iOS (solo macOS):** Xcode 15+ y CocoaPods.
- **Dispositivo físico recomendado** para probar cámara (código de barras, OCR, foto) e impresora térmica Bluetooth.

---

## Instalación

1. **Clonar el repositorio e ingresar al directorio:**
   ```bash
   cd paomar-motors-app
   ```

2. **Instalar dependencias de Flutter:**
   ```bash
   flutter pub get
   ```

3. **Configurar variables globales de entorno (API y Tiempo Real):**
   Copia el archivo de ejemplo y ajusta las URLs de tu servidor:
   ```bash
   cp .env.example.json .env.json
   ```
   *(En Windows PowerShell: `Copy-Item .env.example.json .env.json`)*

   Edita `.env.json`:
   ```json
   {
     "API_BASE_URL": "https://api.paomarmotors.pe/api/v1",
     "REALTIME_BASE_URL": "wss://rt.paomarmotors.pe/ws"
   }
   ```
   > **Nota para emulador Android local:** Usa `http://10.0.2.2:<puerto>/api/v1` para apuntar al `localhost` de tu PC. En dispositivo físico por Wi-Fi, usa la IP local de tu servidor (ej. `http://192.168.1.50:8080/api/v1`).

4. **Ejecutar la aplicación:**
   ```bash
   flutter run --dart-define-from-file=.env.json
   ```

---

## Dónde Están los Datos Globales y Acceso al API

| Recurso | Ubicación | Descripción |
| :--- | :--- | :--- |
| **Configuración Global del API** | `lib/core/config/app_config.dart` | Define `apiBaseUrl`, `realtimeBaseUrl` y timeouts (`connectTimeout`, `receiveTimeout`). Lee los valores vía `String.fromEnvironment(...)`. |
| **Variables por Entorno** | `.env.example.json` → `.env.json` | Archivo JSON para inyectar URLs en tiempo de compilación con `--dart-define-from-file`. |
| **Cliente HTTP e Interceptores** | `lib/core/network/dio_client.dart` | Inyecta `Authorization: Bearer`, renueva sesión (`/auth/mobile/refresh`) y agrega `Idempotency-Key` (UUIDv4). |
| **Credenciales y Contexto Activo** | `lib/core/storage/secure_storage_service.dart` | Almacenamiento cifrado (`flutter_secure_storage`) para tokens, `branch_id` y `warehouse_id`. |
| **Paleta y Temas** | `lib/core/theme/app_theme.dart` | Colores oficiales y temas oscuro de taller / claro de mostrador. |
| **Cola Offline Almacén** | `lib/core/offline/offline_count_db.dart` | Base de datos local SQLite (`drift`) para escaneos sin conexión. |

Para el detalle completo de endpoints `/api/v1` y parámetros, consulta [docs/API_AND_CONFIG.md](docs/API_AND_CONFIG.md).

---

## Compilación para Producción

### Android (APK / App Bundle)
```bash
# APK de distribución interna
flutter build apk --release --dart-define-from-file=.env.json

# App Bundle para Google Play
flutter build appbundle --release --dart-define-from-file=.env.json
```

### iOS (macOS)
```bash
flutter build ipa --release --dart-define-from-file=.env.json
```

También puedes pasar variables directamente sin archivo JSON:
```bash
flutter build apk --release \
  --dart-define=API_BASE_URL=https://api.paomarmotors.pe/api/v1 \
  --dart-define=REALTIME_BASE_URL=wss://rt.paomarmotors.pe/ws
```

---

## Pruebas y Análisis Estático

```bash
# Análisis estático de código
flutter analyze

# Pruebas unitarias (incluye precisión Decimal de IGV 18% y Exonerado Amazonía 0%)
flutter test
```

---

## Estructura del Proyecto

```text
lib/
├── main.dart
├── core/
│   ├── config/app_config.dart          # URLs globales API y WebSocket
│   ├── network/                        # DioClient, Auth/Refresh, Idempotencia, ApiException
│   ├── offline/offline_count_db.dart   # Cola SQLite (Drift) para conteo físico
│   ├── router/app_router.dart          # GoRouter con guards y HomeShell
│   ├── storage/secure_storage_service.dart
│   ├── theme/app_theme.dart            # Modo oscuro taller / claro mostrador
│   └── utils/decimal_utils.dart        # Cálculos exactos con Decimal
└── features/
    ├── auth/                           # Login + Selector de Sucursal y Almacén
    ├── scanner/                        # ProductVisionScanner (Barcode/QR + OCR + Foto)
    ├── inventory/                      # Consulta Rápida, Buscador 150ms y Conteo Físico
    ├── pos/                            # Venta Rápida POS, Caja, Clientes, IGV, PDF/80mm
    └── workshop/                       # Vales de Consumo en Bahía
```
