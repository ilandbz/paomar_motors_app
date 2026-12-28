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
import '../../inventory/presentation/widgets/product_search_sheet.dart';

enum VisionScannerMode {
  barcode('Código', Icons.qr_code_scanner),
  ocr('OEM', Icons.document_scanner_outlined),
  photo('Foto', Icons.camera_alt_outlined);

  const VisionScannerMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Motor de cámara unificado y reutilizable de Paomar Motor's E.I.R.L.
/// Soporta 3 modos conmutables:
/// - Código de Barras/QR (ráfaga, cooldown 1.2s, zoom 1x/2x, linterna real)
/// - OCR de etiquetas OEM/SKU (selección por chips si hay varios códigos)
/// - Reconocimiento Visual por Foto (vista previa + Top 3 candidatos)
class ProductVisionScanner extends ConsumerStatefulWidget {
  const ProductVisionScanner({
    super.key,
    required this.onProductResolved,
    this.initialBurstMode = false,
    this.enableBurstToggle = true,
    this.title = 'Escanear Producto',
  });

  final void Function(CatalogItem item) onProductResolved;
  final bool initialBurstMode;
  final bool enableBurstToggle;
  final String title;

  @override
  ConsumerState<ProductVisionScanner> createState() =>
      _ProductVisionScannerState();
}

class _ProductVisionScannerState extends ConsumerState<ProductVisionScanner>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  VisionScannerMode _mode = VisionScannerMode.barcode;
  late bool _burstMode;
  bool _stillTorchOn = false;
  bool _soundEnabled = true;
  bool _isBusy = false;
  bool _isSwitchingMode = false;
  double _zoom = 0.0;
  int _burstCount = 0;

  // Vista previa de foto en modo Foto mientras el servidor responde
  File? _capturedPreviewFile;
  String? _stillCameraError;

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

  // Animación de línea de escaneo
  late final AnimationController _scanLineCtrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    _scanLineCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_pauseActiveCamera());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_resumeActiveCamera());
    }
  }

  Future<void> _pauseActiveCamera() async {
    try {
      if (_mode == VisionScannerMode.barcode) {
        if (_barcodeController.value.isRunning) {
          await _barcodeController.stop();
        }
      } else {
        await _disposeStillCamera();
      }
    } catch (_) {
      // Evitar errores silenciosos durante transición de ciclo de vida
    }
  }

  Future<void> _resumeActiveCamera() async {
    if (_isSwitchingMode || !mounted) return;
    try {
      if (_mode == VisionScannerMode.barcode) {
        if (!_barcodeController.value.isRunning &&
            !_barcodeController.value.isStarting) {
          await _barcodeController.start();
        }
      } else {
        await _initStillCamera();
      }
    } catch (_) {
      // El errorBuilder o _stillCameraError mostrará el estado en pantalla
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _bannerTimer?.cancel();
    _scanLineCtrl.dispose();
    _barcodeController.dispose();
    _cameraController?.dispose();
    _textRecognizer.close();
    super.dispose();
  }

  Future<void> _switchMode(VisionScannerMode next) async {
    if (_mode == next || _isSwitchingMode) return;
    setState(() {
      _mode = next;
      _stillTorchOn = false;
      _stillCameraError = null;
      _capturedPreviewFile = null;
      _isSwitchingMode = true;
    });

    try {
      if (next == VisionScannerMode.barcode) {
        await _disposeStillCamera();
        // Pequeña pausa para que Android libere el hardware de cámara
        await Future<void>.delayed(const Duration(milliseconds: 120));
        if (mounted && _mode == VisionScannerMode.barcode) {
          await _barcodeController.start();
        }
      } else {
        await _barcodeController.stop();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        if (mounted && _mode != VisionScannerMode.barcode) {
          await _initStillCamera();
        }
      }
    } catch (e) {
      if (mounted) {
        _showBanner('No se pudo cambiar de modo: $e', success: false);
      }
    } finally {
      if (mounted) {
        setState(() => _isSwitchingMode = false);
      }
    }
  }

  Future<void> _retryBarcodeCamera() async {
    try {
      await _barcodeController.stop();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (mounted) {
        await _barcodeController.start();
      }
    } catch (e) {
      _showBanner('No se pudo reiniciar la cámara: $e', success: false);
    }
  }

  Future<void> _initStillCamera() async {
    if (_cameraController != null && _cameraReady) return;
    setState(() => _stillCameraError = null);
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _stillCameraError = 'No se detectó una cámara disponible en este equipo.';
          });
        }
        return;
      }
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
    } on CameraException catch (e) {
      if (mounted) {
        setState(() {
          _stillCameraError = e.code == 'CameraAccessDenied'
              ? 'Permiso de cámara denegado. Habilítalo en Ajustes del teléfono.'
              : 'Error al iniciar la cámara (${e.code}). ${e.description ?? ''}';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _stillCameraError = 'No se pudo iniciar la cámara: $e';
        });
      }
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
        final state = _barcodeController.value;
        if (!state.isRunning || state.torchState == TorchState.unavailable) {
          _showBanner('Linterna no disponible en este momento.', success: false);
          return;
        }
        await _barcodeController.toggleTorch();
      } else if (_cameraController != null && _cameraReady) {
        final next = !_stillTorchOn;
        await _cameraController!.setFlashMode(
          next ? FlashMode.torch : FlashMode.off,
        );
        if (mounted) setState(() => _stillTorchOn = next);
      }
    } catch (_) {
      _showBanner('Linterna no disponible en este equipo.', success: false);
    }
  }

  Future<void> _setZoom(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    setState(() => _zoom = clamped);
    try {
      await _barcodeController.setZoomScale(clamped);
    } catch (_) {
      // Ignorar si el dispositivo no soporta zoom digital
    }
  }

  Future<void> _openManualSearch() async {
    await _pauseActiveCamera();
    if (!mounted) return;
    final item = await ProductSearchSheet.show(context);
    if (!mounted) return;
    if (item != null) {
      _emitResolvedItem(item);
      if (!_burstMode) {
        Navigator.of(context).maybePop(item);
        return;
      }
    }
    await _resumeActiveCamera();
  }

  void _emitResolvedItem(CatalogItem item) {
    widget.onProductResolved(item);
    if (_burstMode && mounted) {
      setState(() => _burstCount++);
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
    if (_isBusy || _isSwitchingMode || _mode != VisionScannerMode.barcode) {
      return;
    }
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
        _emitResolvedItem(result.exactMatch!);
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

  /// Extrae todos los códigos OEM/SKU plausibles detectados (ej. 90915-YZZD2, 15W40, SKU-0042).
  List<String> _extractOemOrSkuCandidates(String rawText) {
    final normalized = rawText.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final regex = RegExp(
      r'\b[A-Z0-9]{2,}(?:[-/][A-Z0-9]{2,})+\b|\b\d{1,2}W\d{2}\b|\b[A-Z0-9]{5,18}\b',
    );
    final seen = <String>{};
    final out = <String>[];
    for (final m in regex.allMatches(normalized)) {
      final token = m.group(0)?.trim();
      if (token != null && token.isNotEmpty && seen.add(token)) {
        // Priorizar tokens con dígitos o guiones (más probables de ser OEM/SKU)
        out.add(token);
      }
    }
    out.sort((a, b) {
      final aScore = (a.contains('-') ? 2 : 0) + (RegExp(r'\d').hasMatch(a) ? 1 : 0);
      final bScore = (b.contains('-') ? 2 : 0) + (RegExp(r'\d').hasMatch(b) ? 1 : 0);
      return bScore.compareTo(aScore);
    });
    return out.take(6).toList();
  }

  Future<void> _captureOcrLabel() async {
    if (_isBusy || _cameraController == null || !_cameraReady) return;
    setState(() => _isBusy = true);
    try {
      final shot = await _cameraController!.takePicture();
      final inputImage = InputImage.fromFilePath(shot.path);
      final recognized = await _textRecognizer.processImage(inputImage);
      final candidates = _extractOemOrSkuCandidates(recognized.text);

      if (candidates.isEmpty) {
        await _triggerFeedback(success: false);
        _showBanner(
          'No se detectó un código legible. Acerca la etiqueta o usa Buscar.',
          success: false,
        );
        return;
      }

      if (candidates.length == 1) {
        _showBanner('Leyendo etiqueta: ${candidates.first}', success: true);
        await _resolveAndEmitCode(candidates.first);
      } else {
        await _triggerFeedback(success: true);
        if (mounted) {
          final picked = await _showOcrCandidatesSheet(candidates);
          if (picked != null && picked.isNotEmpty) {
            await _resolveAndEmitCode(picked);
          }
        }
      }
    } catch (e) {
      await _triggerFeedback(success: false);
      _showBanner('Error al leer etiqueta: $e', success: false);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<String?> _showOcrCandidatesSheet(List<String> codes) {
    return showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Códigos detectados en la etiqueta',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Toca el código OEM o SKU que deseas consultar.',
                style: TextStyle(color: PaomarColors.steelMuted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: codes
                    .map(
                      (code) => ActionChip(
                        avatar: const Icon(Icons.qr_code, size: 16),
                        label: Text(
                          code,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => Navigator.of(ctx).pop(code),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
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
      if (mounted) {
        setState(() => _capturedPreviewFile = fileToSend);
      }

      final candidates =
          await ref.read(inventoryRepositoryProvider).recognizeImage(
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
      if (mounted) {
        setState(() {
          _isBusy = false;
          _capturedPreviewFile = null;
        });
      }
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
                        _emitResolvedItem(item);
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
                        _emitResolvedItem(item);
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

  Widget _buildCameraErrorPanel({
    required String message,
    required VoidCallback onRetry,
  }) {
    return Container(
      color: PaomarColors.darkBackground,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 150),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: PaomarColors.error.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.videocam_off_outlined,
                  size: 40,
                  color: PaomarColors.error,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'No se pudo abrir la cámara',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: PaomarColors.steelMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Reintentar'),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _openManualSearch,
                    icon: const Icon(Icons.keyboard_outlined, size: 18),
                    label: const Text('Buscar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBarcodeError(BuildContext context, MobileScannerException error) {
    final detail = error.errorDetails?.message;
    final message = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'Activa el permiso de cámara en los Ajustes de Android para escanear códigos.',
      MobileScannerErrorCode.unsupported =>
        'Este equipo no tiene una cámara compatible para el escáner.',
      MobileScannerErrorCode.controllerInitializing =>
        'La cámara todavía se está iniciando. Espera un momento o reintenta.',
      _ =>
        'Ocurrió un fallo al inicializar el lector (${error.errorCode.name}).'
            '${detail != null && detail.isNotEmpty ? '\n$detail' : ''}',
    };

    return _buildCameraErrorPanel(
      message: message,
      onRetry: _retryBarcodeCamera,
    );
  }

  @override
  Widget build(BuildContext context) {
    final roiSize = switch (_mode) {
      VisionScannerMode.barcode => const Size(270, 200),
      VisionScannerMode.ocr => const Size(310, 108),
      VisionScannerMode.photo => const Size(280, 260),
    };

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Buscar por SKU, nombre o OEM',
            icon: const Icon(Icons.keyboard_outlined),
            onPressed: _openManualSearch,
          ),
          IconButton(
            tooltip: _soundEnabled ? 'Silenciar beep' : 'Activar beep',
            icon: Icon(_soundEnabled ? Icons.volume_up : Icons.volume_off),
            onPressed: () => setState(() => _soundEnabled = !_soundEnabled),
          ),
          if (_mode == VisionScannerMode.barcode)
            ValueListenableBuilder<MobileScannerState>(
              valueListenable: _barcodeController,
              builder: (_, state, __) {
                final available =
                    state.isRunning && state.torchState != TorchState.unavailable;
                final isOn = state.torchState == TorchState.on;
                return IconButton(
                  tooltip: 'Linterna',
                  icon: Icon(isOn ? Icons.flash_on : Icons.flash_off),
                  onPressed: available ? _toggleTorch : null,
                );
              },
            )
          else
            IconButton(
              tooltip: 'Linterna',
              icon: Icon(_stillTorchOn ? Icons.flash_on : Icons.flash_off),
              onPressed: _cameraReady ? _toggleTorch : null,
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
              errorBuilder: _buildBarcodeError,
              placeholderBuilder: (_) => const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 12),
                    Text(
                      'Iniciando cámara...',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            )
          else if (_capturedPreviewFile != null)
            Image.file(_capturedPreviewFile!, fit: BoxFit.cover)
          else if (_stillCameraError != null)
            _buildCameraErrorPanel(
              message: _stillCameraError!,
              onRetry: _initStillCamera,
            )
          else if (_cameraController != null && _cameraReady)
            CameraPreview(_cameraController!)
          else
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.white),
                  SizedBox(height: 12),
                  Text(
                    'Preparando cámara...',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),

          // 2. Máscara oscura + recuadro guía (ROI) con esquinas y línea animada
          if (_mode == VisionScannerMode.barcode ||
              (_cameraReady && _stillCameraError == null))
            IgnorePointer(
              child: CustomPaint(
                painter: _ScannerOverlayPainter(
                  roiSize: roiSize,
                  borderColor: _isBusy
                      ? PaomarColors.warning
                      : PaomarColors.primaryAction,
                  verticalOffset: -52,
                ),
                child: _mode == VisionScannerMode.barcode
                    ? AnimatedBuilder(
                        animation: _scanLineCtrl,
                        builder: (_, __) {
                          return LayoutBuilder(
                            builder: (_, constraints) {
                              final top = (constraints.maxHeight - roiSize.height) / 2 -
                                  52 +
                                  16 +
                                  (_scanLineCtrl.value * (roiSize.height - 32));
                              final left = (constraints.maxWidth - roiSize.width) / 2 + 16;
                              return Stack(
                                children: [
                                  Positioned(
                                    top: top,
                                    left: left,
                                    child: Container(
                                      width: roiSize.width - 32,
                                      height: 2,
                                      decoration: BoxDecoration(
                                        color: PaomarColors.primaryAction
                                            .withValues(alpha: 0.9),
                                        boxShadow: [
                                          BoxShadow(
                                            color: PaomarColors.primaryAction
                                                .withValues(alpha: 0.6),
                                            blurRadius: 8,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                      )
                    : null,
              ),
            ),

          // 3. Banner visual no bloqueante (Verde/Rojo) o contador de ráfaga
          if (_bannerText != null)
            Positioned(
              top: 14,
              left: 16,
              right: 16,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: (_bannerIsSuccess
                          ? PaomarColors.success
                          : PaomarColors.error)
                      .withValues(alpha: 0.94),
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
            )
          else if (_burstMode && _burstCount > 0)
            Positioned(
              top: 14,
              right: 16,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: PaomarColors.success.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$_burstCount ${_burstCount == 1 ? 'ítem' : 'ítems'}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ),

          // 4. Panel inferior de controles (Modos, Zoom 1x/2x, Ráfaga y Disparo)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              decoration: BoxDecoration(
                color: PaomarColors.darkBackground.withValues(alpha: 0.94),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Conmutador de 3 modos en una sola línea limpia
                    SegmentedButton<VisionScannerMode>(
                      showSelectedIcon: false,
                      segments: VisionScannerMode.values
                          .map(
                            (m) => ButtonSegment<VisionScannerMode>(
                              value: m,
                              label: Text(
                                m.label,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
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
                          _ZoomChip(
                            label: '1x',
                            selected: _zoom < 0.25,
                            onTap: () => _setZoom(0.0),
                          ),
                          const SizedBox(width: 6),
                          _ZoomChip(
                            label: '2x',
                            selected: _zoom >= 0.25,
                            onTap: () => _setZoom(0.5),
                          ),
                          Expanded(
                            child: Slider(
                              value: _zoom,
                              min: 0.0,
                              max: 1.0,
                              onChanged: _setZoom,
                            ),
                          ),
                          if (widget.enableBurstToggle)
                            FilterChip(
                              selected: _burstMode,
                              label: const Text('Ráfaga'),
                              onSelected: (v) => setState(() => _burstMode = v),
                            ),
                        ],
                      ),
                    ] else if (_mode == VisionScannerMode.ocr) ...[
                      ElevatedButton.icon(
                        onPressed:
                            (_isBusy || !_cameraReady) ? null : _captureOcrLabel,
                        icon: const Icon(Icons.document_scanner),
                        label: Text(
                          _isBusy
                              ? 'LEYENDO ETIQUETA...'
                              : 'LEER CÓDIGO OEM / SKU',
                        ),
                      ),
                    ] else ...[
                      ElevatedButton.icon(
                        onPressed: (_isBusy || !_cameraReady)
                            ? null
                            : _captureAndRecognizePhoto,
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

class _ZoomChip extends StatelessWidget {
  const _ZoomChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? PaomarColors.primaryAction
              : PaomarColors.darkSurfaceElevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected
                ? PaomarColors.primaryAction
                : PaomarColors.darkBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : PaomarColors.steelMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Dibuja una máscara semitransparente alrededor del recuadro guía (ROI) y sus esquinas.
class _ScannerOverlayPainter extends CustomPainter {
  const _ScannerOverlayPainter({
    required this.roiSize,
    required this.borderColor,
    this.verticalOffset = 0,
  });

  final Size roiSize;
  final Color borderColor;
  final double verticalOffset;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + verticalOffset);
    final roiRect = Rect.fromCenter(
      center: center,
      width: roiSize.width,
      height: roiSize.height,
    );
    final rrect = RRect.fromRectAndRadius(roiRect, const Radius.circular(16));

    final overlayPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.52),
    );

    canvas.drawRRect(
      rrect,
      Paint()
        ..color = borderColor.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Esquinas resaltadas para guiar el encuadre
    const cornerLen = 24.0;
    final cornerPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    final l = roiRect.left;
    final r = roiRect.right;
    final t = roiRect.top;
    final b = roiRect.bottom;

    // Arriba izquierda
    canvas.drawLine(Offset(l, t + cornerLen), Offset(l, t + 10), cornerPaint);
    canvas.drawLine(Offset(l + 10, t), Offset(l + cornerLen, t), cornerPaint);
    // Arriba derecha
    canvas.drawLine(Offset(r - cornerLen, t), Offset(r - 10, t), cornerPaint);
    canvas.drawLine(Offset(r, t + 10), Offset(r, t + cornerLen), cornerPaint);
    // Abajo izquierda
    canvas.drawLine(Offset(l, b - cornerLen), Offset(l, b - 10), cornerPaint);
    canvas.drawLine(Offset(l + 10, b), Offset(l + cornerLen, b), cornerPaint);
    // Abajo derecha
    canvas.drawLine(Offset(r - cornerLen, b), Offset(r - 10, b), cornerPaint);
    canvas.drawLine(Offset(r, b - 10), Offset(r, b - cornerLen), cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _ScannerOverlayPainter oldDelegate) {
    return oldDelegate.roiSize != roiSize ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.verticalOffset != verticalOffset;
  }
}
