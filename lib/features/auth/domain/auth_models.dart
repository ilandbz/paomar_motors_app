/// Usuario autenticado retornado por `/api/v1/auth/mobile/login` y `/api/v1/auth/me`.
class AuthUser {
  const AuthUser({
    required this.userId,
    required this.branchId,
    required this.username,
    required this.roleCode,
    required this.permissions,
  });

  final String userId;
  final String branchId;
  final String username;
  final String roleCode;
  final List<String> permissions;

  bool hasPermission(String permission) =>
      permissions.contains(permission) || roleCode.toUpperCase() == 'ADMIN';

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      userId: json['user_id']?.toString() ?? '',
      branchId: json['branch_id']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      roleCode: json['role_code']?.toString() ?? '',
      permissions: (json['permissions'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

/// Contexto operativo obligatorio (sucursal y almacén activos).
class OperatingContext {
  const OperatingContext({
    required this.branchId,
    required this.branchName,
    required this.warehouseId,
    required this.warehouseName,
  });

  final String branchId;
  final String branchName;
  final String warehouseId;
  final String warehouseName;
}

class BranchOption {
  const BranchOption({
    required this.id,
    required this.name,
    required this.warehouses,
  });

  final String id;
  final String name;
  final List<WarehouseOption> warehouses;
}

class WarehouseOption {
  const WarehouseOption({required this.id, required this.name});

  final String id;
  final String name;
}

class AuthState {
  const AuthState({
    this.user,
    this.context,
    this.isAuthenticated = false,
  });

  final AuthUser? user;
  final OperatingContext? context;
  final bool isAuthenticated;

  bool get hasOperatingContext =>
      context != null &&
      context!.branchId.isNotEmpty &&
      context!.warehouseId.isNotEmpty;

  AuthState copyWith({
    AuthUser? user,
    OperatingContext? context,
    bool? isAuthenticated,
    bool clearContext = false,
  }) {
    return AuthState(
      user: user ?? this.user,
      context: clearContext ? null : (context ?? this.context),
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
    );
  }
}
