import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../data/auth_repository.dart';
import '../domain/auth_models.dart';

class AuthController extends AsyncNotifier<AuthState> {
  @override
  Future<AuthState> build() async {
    // Registrar callback de expiración de sesión para DioClient
    ref.read(sessionExpiredCallbackProvider.notifier).state = () {
      state = const AsyncData(AuthState(isAuthenticated: false));
    };

    final storage = ref.read(secureStorageProvider);
    final token = await storage.getAccessToken();
    if (token == null || token.isEmpty) {
      return const AuthState(isAuthenticated: false);
    }

    try {
      final user = await ref.read(authRepositoryProvider).me();
      final savedCtx = await storage.getContext();
      OperatingContext? opContext;
      if (savedCtx.branchId != null &&
          savedCtx.warehouseId != null &&
          savedCtx.branchId!.isNotEmpty &&
          savedCtx.warehouseId!.isNotEmpty) {
        opContext = OperatingContext(
          branchId: savedCtx.branchId!,
          branchName: savedCtx.branchName ?? 'Sucursal Activa',
          warehouseId: savedCtx.warehouseId!,
          warehouseName: savedCtx.warehouseName ?? 'Almacén Activo',
        );
      }
      return AuthState(
        user: user,
        context: opContext,
        isAuthenticated: true,
      );
    } catch (_) {
      await storage.clearAll();
      return const AuthState(isAuthenticated: false);
    }
  }

  Future<void> login({
    required String username,
    required String password,
  }) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final repo = ref.read(authRepositoryProvider);
      final storage = ref.read(secureStorageProvider);
      final deviceName = 'PaomarMobile-${Platform.operatingSystem}';

      final result = await repo.login(
        username: username.trim(),
        password: password,
        deviceName: deviceName,
      );

      await storage.saveTokens(
        accessToken: result.accessToken,
        refreshToken: result.refreshToken,
      );

      final savedCtx = await storage.getContext();
      OperatingContext? opContext;
      if (savedCtx.branchId != null && savedCtx.warehouseId != null) {
        opContext = OperatingContext(
          branchId: savedCtx.branchId!,
          branchName: savedCtx.branchName ?? 'Sucursal Principal',
          warehouseId: savedCtx.warehouseId!,
          warehouseName: savedCtx.warehouseName ?? 'Almacén Central',
        );
      }

      return AuthState(
        user: result.user,
        context: opContext,
        isAuthenticated: true,
      );
    });
  }

  Future<void> setOperatingContext(OperatingContext context) async {
    final storage = ref.read(secureStorageProvider);
    await storage.saveContext(
      branchId: context.branchId,
      branchName: context.branchName,
      warehouseId: context.warehouseId,
      warehouseName: context.warehouseName,
    );
    final current = state.valueOrNull ?? const AuthState();
    state = AsyncData(current.copyWith(context: context));
  }

  Future<void> logout() async {
    try {
      await ref.read(authRepositoryProvider).logout();
    } catch (_) {
      // Continuar con limpieza local aunque falle la red
    }
    await ref.read(secureStorageProvider).clearAll();
    state = const AsyncData(AuthState(isAuthenticated: false));
  }
}

final authControllerProvider =
    AsyncNotifierProvider<AuthController, AuthState>(AuthController.new);
