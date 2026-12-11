import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../domain/auth_models.dart';
import 'auth_controller.dart';

/// Selección obligatoria de Sucursal (`branch_id`) y Almacén (`warehouse_id`) activos.
class ContextSelectorScreen extends ConsumerStatefulWidget {
  const ContextSelectorScreen({super.key});

  @override
  ConsumerState<ContextSelectorScreen> createState() =>
      _ContextSelectorScreenState();
}

class _ContextSelectorScreenState extends ConsumerState<ContextSelectorScreen> {
  // Catálogo base de sucursales/almacenes (en producción se puede hidratar desde /branches)
  late final List<BranchOption> _branches;
  BranchOption? _selectedBranch;
  WarehouseOption? _selectedWarehouse;

  @override
  void initState() {
    super.initState();
    final userBranchId =
        ref.read(authControllerProvider).valueOrNull?.user?.branchId;
    final defaultBranchId = (userBranchId != null && userBranchId.isNotEmpty)
        ? userBranchId
        : '00000000-0000-0000-0000-000000000001';

    _branches = [
      BranchOption(
        id: defaultBranchId,
        name: 'Sede Principal - Mostrador y Taller',
        warehouses: const [
          WarehouseOption(
            id: '00000000-0000-0000-0000-000000000101',
            name: 'Almacén Central de Repuestos',
          ),
          WarehouseOption(
            id: '00000000-0000-0000-0000-000000000102',
            name: 'Almacén de Lubricantes y Taller',
          ),
        ],
      ),
      const BranchOption(
        id: '00000000-0000-0000-0000-000000000002',
        name: 'Sucursal Amazonía',
        warehouses: [
          WarehouseOption(
            id: '00000000-0000-0000-0000-000000000201',
            name: 'Almacén Sucursal Amazonía',
          ),
        ],
      ),
    ];

    _selectedBranch = _branches.first;
    _selectedWarehouse = _branches.first.warehouses.first;
  }

  Future<void> _confirm() async {
    if (_selectedBranch == null || _selectedWarehouse == null) return;
    await ref.read(authControllerProvider.notifier).setOperatingContext(
          OperatingContext(
            branchId: _selectedBranch!.id,
            branchName: _selectedBranch!.name,
            warehouseId: _selectedWarehouse!.id,
            warehouseName: _selectedWarehouse!.name,
          ),
        );
    if (mounted) {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authControllerProvider).valueOrNull?.user;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Seleccionar Sucursal y Almacén'),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authControllerProvider.notifier).logout(),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (user != null)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      backgroundColor: PaomarColors.primaryAction,
                      child: Icon(Icons.badge_outlined, color: Colors.white),
                    ),
                    title: Text(
                      user.username,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text('Perfil: ${user.roleCode}'),
                  ),
                ),
              const SizedBox(height: 20),
              const Text(
                'Sucursal activa',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              ),
              const SizedBox(height: 8),
              ..._branches.map((branch) {
                final selected = _selectedBranch?.id == branch.id;
                return Card(
                  color: selected
                      ? PaomarColors.primaryAction.withValues(alpha: 0.16)
                      : null,
                  child: RadioListTile<String>(
                    value: branch.id,
                    groupValue: _selectedBranch?.id,
                    title: Text(branch.name),
                    onChanged: (_) {
                      setState(() {
                        _selectedBranch = branch;
                        _selectedWarehouse = branch.warehouses.first;
                      });
                    },
                  ),
                );
              }),
              const SizedBox(height: 20),
              const Text(
                'Almacén activo',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              ),
              const SizedBox(height: 8),
              if (_selectedBranch != null)
                ..._selectedBranch!.warehouses.map((wh) {
                  final selected = _selectedWarehouse?.id == wh.id;
                  return Card(
                    color: selected
                        ? PaomarColors.success.withValues(alpha: 0.15)
                        : null,
                    child: RadioListTile<String>(
                      value: wh.id,
                      groupValue: _selectedWarehouse?.id,
                      title: Text(wh.name),
                      onChanged: (_) => setState(() => _selectedWarehouse = wh),
                    ),
                  );
                }),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: _confirm,
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('CONTINUAR AL SISTEMA'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
