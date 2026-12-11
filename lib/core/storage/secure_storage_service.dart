import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Almacenamiento cifrado de credenciales y contexto operativo.
/// Prohibido usar SharedPreferences para tokens.
class SecureStorageService {
  SecureStorageService(this._storage);

  final FlutterSecureStorage _storage;

  static const _kAccessToken = 'paomar_access_token';
  static const _kRefreshToken = 'paomar_refresh_token';
  static const _kBranchId = 'paomar_branch_id';
  static const _kBranchName = 'paomar_branch_name';
  static const _kWarehouseId = 'paomar_warehouse_id';
  static const _kWarehouseName = 'paomar_warehouse_name';

  Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _storage.write(key: _kAccessToken, value: accessToken);
    await _storage.write(key: _kRefreshToken, value: refreshToken);
  }

  Future<String?> getAccessToken() => _storage.read(key: _kAccessToken);
  Future<String?> getRefreshToken() => _storage.read(key: _kRefreshToken);

  Future<void> saveContext({
    required String branchId,
    required String branchName,
    required String warehouseId,
    required String warehouseName,
  }) async {
    await _storage.write(key: _kBranchId, value: branchId);
    await _storage.write(key: _kBranchName, value: branchName);
    await _storage.write(key: _kWarehouseId, value: warehouseId);
    await _storage.write(key: _kWarehouseName, value: warehouseName);
  }

  Future<({String? branchId, String? branchName, String? warehouseId, String? warehouseName})>
      getContext() async {
    final branchId = await _storage.read(key: _kBranchId);
    final branchName = await _storage.read(key: _kBranchName);
    final warehouseId = await _storage.read(key: _kWarehouseId);
    final warehouseName = await _storage.read(key: _kWarehouseName);
    return (
      branchId: branchId,
      branchName: branchName,
      warehouseId: warehouseId,
      warehouseName: warehouseName,
    );
  }

  Future<void> clearAll() async {
    await _storage.deleteAll();
  }
}

final secureStorageProvider = Provider<SecureStorageService>((ref) {
  const storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );
  return SecureStorageService(storage);
});
