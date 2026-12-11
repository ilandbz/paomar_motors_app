import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../inventory/data/inventory_repository.dart';
import '../../inventory/domain/inventory_models.dart';

enum VisionScannerMode {
  barcode('Código / QR', Icons.qr_code_scanner),
  ocr('Etiqueta OEM', Icons.document_scanner_outlined),
  photo('Foto Repuesto', Icons.camera_alt_outlined);

  const VisionScannerMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Motor de cámara unificado y reutilizable de Paomar Motor's E.I.R.L.
/// Soporta 3 modos conmutables: Código de Barras/QR (con ráfaga y cooldown 1.2s),
/// OCR de etiquetas OEM/SKU y Reconocimiento Visual por Foto (Top 3 candidatos).
class ProductVisionScanner extends ConsumerStatefulWidget {
  const ProductVisionScanner({
    super.key,
    required this.onProductResolved,
    this.initialBurstMode = false,
    this.enableBurstToggle = true,
    this.title = 'Escáner de Productos',
  });

  final void Function(CatalogItem item) onProductResolved;
  final bool initialBurstMode;
  final bool enableBurstToggle;
  final String title;

  @override
  ConsumerState<ProductVisionScanner> createState() =>
      _ProductVisionScannerState();
}

class _ProductVisionScannerState extends ConsumerState<ProductVisionScanner> {
  VisionScannerMode _mode = VisionScannerMode.barcode;
  late bool _burstMode;
  bool _torchOn = false;
  bool _soundEnabled = true;
  bool _isBusy = false;
  double _zoom = 0.0;

  // Anti-rebote (cooldown de 1.2s por código)
  final Map<String, DateTime> _lastScannedAt = {};
  static const Duration _scanCooldown = Duration(milliseconds: 1200);

  // Banner visual no bloqueante
  String? _bannerText;
  bool _bannerIsSuccess = true;
  Timer? _bannerTimer;

  // Controladores de cámara
  late final MobileScannerController _barcodeController;
  CameraController? _cameraController;
  bool _cameraReady = false;
  final TextRecognizer _textRecognizer =
      TextRecognizer(script: TextRecognitionScript.latin);

  @override
  void initState() {
    super.initState();
    _burstMode = widget.initialBurstMode;
    _barcodeController = MobileScannerController(
      detectionSpeed: DetectionSpeed.normal,
      formats: const [
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.upcA,
        BarcodeFormat.qrCode,
      ],
    );
  }

  @override
  void dispose() {
    _bannerTimer?.cancel();
    _barcodeController.dispose();
    _cameraController?.dispose();
    _textRecognizer.close();
    super.dispose();
  }

  Future<void> _switchMode(VisionScannerMode next) async {
    if (_mode == next) return;
    setState(() {
      _mode = next;
      _torchOn = false;
    });

    if (next == VisionScannerMode.barcode) {
      await _disposeStillCamera();
      await _barcodeController.start();
    } else {
      await _barcodeController.stop();
      await _initStillCamera();
    }
  }

  Future<void> _initStillCamera() async {
    if (_cameraController != null && _cameraReady) return;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return;
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _cameraController = controller;
        _cameraReady = true;
      });
    } catch (e) {
      _showBanner('No se pudo iniciar la cámara: $e', success: false);
    }
  }

  Future<void> _disposeStillCamera() async {
    final ctrl = _cameraController;
    _cameraController = null;
    _cameraReady = false;
    await ctrl?.dispose();
  }

  Future<void> _toggleTorch() async {
    try {
      if (_mode == VisionScannerMode.barcode) {
        await _barcodeController.toggleTorch();
      } else if (_cameraController != null && _cameraReady) {
        await _cameraController!.setFlashMode(
          _torchOn ? FlashMode.off : FlashMode.torch,
        );
      }
      setState(() => _torchOn = !_torchOn);
    } catch (_) {
      _showBanner('Linterna no disponible en este equipo.', success: false);
    }
  }

  void _showBanner(String message, {required bool success}) {
    _bannerTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _bannerText = message;
      _bannerIsSuccess = success;
    });
    _bannerTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _bannerText = null);
      }
    });
  }

  Future<void> _triggerFeedback({required bool success}) async {
    if (success) {
      await HapticFeedback.mediumImpact();
      if (_soundEnabled) {
        await SystemSound.play(SystemSoundType.click);
      }
    } else {
      await HapticFeedback.heavyImpact();
    }
  }

  Future<void> _onBarcodeDetect(BarcodeCapture capture) async {
    if (_isBusy || _mode != VisionScannerMode.barcode) return;
    final rawCode = capture.barcodes
        .map((b) => b.rawValue?.trim())
        .firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);
    if (rawCode == null) return;

    // Anti-rebote: cooldown de 1.2 segundos por código
    final now = DateTime.now();
    final last = _lastScannedAt[rawCode];
    if (last != null && now.difference(last) < _scanCooldown) {
      return;
    }
    _lastScannedAt[rawCode] = now;

    await _resolveAndEmitCode(rawCode);
  }

  Future<void> _resolveAndEmitCode(String code) async {
    final opCtx = ref.read(authControllerProvider).valueOrNull?.context;
    if (opCtx == null) {
      _showBanner('Selecciona sucursal y almacén activos.', success: false);
      return;
    }

    setState(() => _isBusy = true);
    try {
      final repo = ref.read(inventoryRepositoryProvider);
      final result = await repo.resolveCode(
        branchId: opCtx.branchId,
        warehouseId: opCtx.warehouseId,
        code: code,
      );

      if (result.exactMatch != null) {
        await _triggerFeedback(success: true);
        _showBanner(
          '${result.exactMatch!.name} (${result.exactMatch!.sku})',
          success: true,
        );
        widget.onProductResolved(result.exactMatch!);
        if (!_burstMode && mounted) {
          Navigator.of(context).maybePop(result.exactMatch);
        }
      } else if (result.suggestions.isNotEmpty) {
        await _triggerFeedback(success: true);
        if (mounted) {
          await _showSuggestionsSheet(
            title: 'Coincidencias para "$code"',
            items: result.suggestions,
          );
        }
      } else {
        await _triggerFeedback(success: false);
        _showBanner('Código no encontrado: $code', success: false);
      }
    } catch (e) {
      await _triggerFeedback(success: false);
      _showBanner(e.toString(), success: false);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Normaliza texto OCR para extraer códigos OEM/SKU (ej. 90915-YZZD2, 15W40, SKU-0042).
  String? _extractOemOrSku(String rawText) {
    final normalized = rawText.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final regex = RegExp(r'\b[A-Z0-9]{2,}(?:[-/][A-Z0-9]{2,})+\b|\b\d{1,2}W\d{2}\b|\b[A-Z0-9]{5,18}\b');
    final match = regex.firstMatch(normalized);
    return match?.group(0)?.trim();
  }

  Future<void> _captureOcrLabel() async {
    if (_isBusy || _cameraController == null || !_cameraReady) return;
    setState(() => _isBusy = true);
    try {
      final shot = await _cameraController!.takePicture();
      final inputImage = InputImage.fromFilePath(shot.path);
      final recognized = await _textRecognizer.processImage(inputImage);
      final candidateCode = _extractOemOrSku(recognized.text);

      if (candidateCode == null || candidateCode.isEmpty) {
        await _triggerFeedback(success: false);
        _showBanner(
          'No se detectó un código OEM/SKU legible. Acerca la etiqueta al recuadro.',
          success: false,
        );
        return;
      }

      _showBanner('Leyendo etiqueta: $candidateCode', success: true);
      await _resolveAndEmitCode(candidateCode);
    } catch (e) {
      await _triggerFeedback(success: false);
      _showBanner('Error al leer etiqueta: $e', success: false);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _captureAndRecognizePhoto() async {
    if (_isBusy || _cameraController == null || !_cameraReady) return;
    final opCtx = ref.read(authControllerProvider).valueOrNull?.context;
    if (opCtx == null) {
      _showBanner('Selecciona sucursal y almacén activos.', success: false);
      return;
    }

    setState(() => _isBusy = true);
    try {
      final shot = await _cameraController!.takePicture();
      final tempDir = await getTemporaryDirectory();
      final targetPath = p.join(
        tempDir.path,
        'paomar_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );

      final compressed = await FlutterImageCompress.compressAndGetFile(
        shot.path,
        targetPath,
        quality: 72,
        minWidth: 1024,
        minHeight: 1024,
      );

      final fileToSend = File(compressed?.path ?? shot.path);
      final candidates = await ref.read(inventoryRepositoryProvider).recognizeImage(
            branchId: opCtx.branchId,
            warehouseId: opCtx.warehouseId,
            imageFile: fileToSend,
          );

      if (candidates.isEmpty) {
        await _triggerFeedback(success: false);
        _showBanner('No se identificaron productos coincidentes.', success: false);
        return;
      }

      await _triggerFeedback(success: true);
      if (mounted) {
        await _showPhotoCandidatesSheet(candidates);
      }
    } catch (e) {
      await _triggerFeedback(success: false);
      _showBanner(e.toString(), success: false);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _showPhotoCandidatesSheet(
    List<RecognizedCandidate> candidates,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Top 3 candidatos identificados',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Toca un producto para confirmarlo en un paso.',
                  style: TextStyle(color: PaomarColors.steelMuted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                ...candidates.map((c) {
                  final item = c.item;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      title: Text(
                        item.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'SKU: ${item.sku} • Anaquel: ${item.shelfLocation ?? "Sin asignar"}\n'
                        'Disponible: ${DecimalUtils.formatQty(item.availableQty)} • ${DecimalUtils.formatPen(item.salePrice)}',
                      ),
                      isThreeLine: true,
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: PaomarColors.success.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${c.confidencePercent}%',
                          style: const TextStyle(
                            color: PaomarColors.success,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        widget.onProductResolved(item);
                        _showBanner('Confirmado: ${item.name}', success: true);
                        if (!_burstMode && mounted) {
                          Navigator.of(context).maybePop(item);
                        }
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showSuggestionsSheet({
    required String title,
    required List<CatalogItem> items,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                ...items.take(5).map(
                  (item) => Card(
                    child: ListTile(
                      title: Text(item.name),
                      subtitle: Text(
                        'SKU: ${item.sku} • Disp: ${DecimalUtils.formatQty(item.availableQty)}',
                      ),
                      trailing: Text(
                        DecimalUtils.formatPen(item.salePrice),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        widget.onProductResolved(item);
                        if (!_burstMode && mounted) {
                          Navigator.of(context).maybePop(item);
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: _soundEnabled ? 'Silenciar beep' : 'Activar beep',
            icon: Icon(_soundEnabled ? Icons.volume_up : Icons.volume_off),
            onPressed: () => setState(() => _soundEnabled = !_soundEnabled),
          ),
          IconButton(
            tooltip: 'Linterna',
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: _toggleTorch,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Vista de cámara según modo activo
          if (_mode == VisionScannerMode.barcode)
            MobileScanner(
              controller: _barcodeController,
              onDetect: _onBarcodeDetect,
            )
          else if (_cameraController != null && _cameraReady)
            CameraPreview(_cameraController!)
          else
            const Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),

          // 2. Recuadro guía (ROI)
          IgnorePointer(
            child: Center(
              child: Container(
                width: _mode == VisionScannerMode.ocr ? 300 : 260,
                height: _mode == VisionScannerMode.ocr ? 110 : 220,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _isBusy
                        ? PaomarColors.warning
                        : PaomarColors.primaryAction,
                    width: 2.5,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),

          // 3. Banner visual no bloqueante (Verde/Rojo)
          if (_bannerText != null)
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: (_bannerIsSuccess
                          ? PaomarColors.success
                          : PaomarColors.error)
                      .withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      _bannerIsSuccess
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _bannerText!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 4. Panel inferior de controles (Modos, Zoom, Ráfaga y Disparo)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              decoration: BoxDecoration(
                color: PaomarColors.darkBackground.withValues(alpha: 0.92),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Conmutador de 3 modos
                    SegmentedButton<VisionScannerMode>(
                      segments: VisionScannerMode.values
                          .map(
                            (m) => ButtonSegment<VisionScannerMode>(
                              value: m,
                              label: Text(m.label, style: const TextStyle(fontSize: 12)),
                              icon: Icon(m.icon, size: 18),
                            ),
                          )
                          .toList(),
                      selected: {_mode},
                      onSelectionChanged: (set) => _switchMode(set.first),
                    ),
                    const SizedBox(height: 12),

                    // Controles específicos de cada modo
                    if (_mode == VisionScannerMode.barcode) ...[
                      Row(
                        children: [
                          const Icon(Icons.zoom_in, color: Colors.white70, size: 18),
                          Expanded(
                            child: Slider(
                              value: _zoom,
                              min: 0.0,
                              max: 1.0,
                              onChanged: (v) {
                                setState(() => _zoom = v);
                                _barcodeController.setZoomScale(v);
                              },
                            ),
                          ),
                          if (widget.enableBurstToggle)
                            FilterChip(
                              selected: _burstMode,
                              label: const Text('Modo Ráfaga'),
                              onSelected: (v) => setState(() => _burstMode = v),
                            ),
                        ],
                      ),
                    ] else if (_mode == VisionScannerMode.ocr) ...[
                      ElevatedButton.icon(
                        onPressed: _isBusy ? null : _captureOcrLabel,
                        icon: const Icon(Icons.document_scanner),
                        label: Text(
                          _isBusy
                              ? 'LEYENDO ETIQUETA...'
                              : 'LEER CÓDIGO OEM / SKU',
                        ),
                      ),
                    ] else ...[
                      ElevatedButton.icon(
                        onPressed: _isBusy ? null : _captureAndRecognizePhoto,
                        icon: const Icon(Icons.camera_alt),
                        label: Text(
                          _isBusy
                              ? 'IDENTIFICANDO REPUESTO...'
                              : 'TOMAR FOTO E IDENTIFICAR',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
