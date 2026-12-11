import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/auth_controller.dart';
import '../../features/auth/presentation/context_selector_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/inventory/presentation/physical_count_screen.dart';
import '../../features/inventory/presentation/stock_lookup_screen.dart';
import '../../features/pos/presentation/pos_screen.dart';
import '../../features/workshop/presentation/workshop_voucher_screen.dart';
import '../theme/app_theme.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final authAsync = ref.watch(authControllerProvider);

  return GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      if (authAsync.isLoading) return null;
      final auth = authAsync.valueOrNull;
      final loggedIn = auth?.isAuthenticated == true;
      final hasContext = auth?.hasOperatingContext == true;
      final loc = state.matchedLocation;

      if (!loggedIn) {
        return loc == '/login' ? null : '/login';
      }
      if (!hasContext) {
        return loc == '/context' ? null : '/context';
      }
      if (loc == '/login') {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (_, __) => const LoginScreen(),
      ),
      GoRoute(
        path: '/context',
        builder: (_, __) => const ContextSelectorScreen(),
      ),
      GoRoute(
        path: '/home',
        builder: (_, __) => const HomeShellScreen(),
      ),
    ],
  );
});

class HomeShellScreen extends ConsumerStatefulWidget {
  const HomeShellScreen({super.key});

  @override
  ConsumerState<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends ConsumerState<HomeShellScreen> {
  int _tabIndex = 0;

  static const _titles = [
    'Consulta Rápida',
    'Conteo Físico',
    'Venta Rápida POS',
    'Vales de Taller',
  ];

  static const _screens = [
    StockLookupScreen(),
    PhysicalCountScreen(),
    PosScreen(),
    WorkshopVoucherScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final opCtx = ref.watch(authControllerProvider).valueOrNull?.context;
    final themeMode = ref.watch(themeModeProvider);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_titles[_tabIndex]),
            if (opCtx != null)
              Text(
                '${opCtx.branchName} • ${opCtx.warehouseName}',
                style: const TextStyle(
                  fontSize: 11,
                  color: PaomarColors.steelMuted,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Cambiar sucursal / almacén',
            icon: const Icon(Icons.store_mall_directory_outlined),
            onPressed: () => context.go('/context'),
          ),
          IconButton(
            tooltip: themeMode == ThemeMode.dark
                ? 'Modo Claro (Mostrador)'
                : 'Modo Oscuro (Taller)',
            icon: Icon(
              themeMode == ThemeMode.dark ? Icons.light_mode : Icons.dark_mode,
            ),
            onPressed: () {
              ref.read(themeModeProvider.notifier).state =
                  themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
            },
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authControllerProvider.notifier).logout(),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: _screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner_outlined),
            selectedIcon: Icon(Icons.qr_code_scanner),
            label: 'Consulta',
          ),
          NavigationDestination(
            icon: Icon(Icons.fact_check_outlined),
            selectedIcon: Icon(Icons.fact_check),
            label: 'Conteo',
          ),
          NavigationDestination(
            icon: Icon(Icons.point_of_sale_outlined),
            selectedIcon: Icon(Icons.point_of_sale),
            label: 'POS',
          ),
          NavigationDestination(
            icon: Icon(Icons.build_outlined),
            selectedIcon: Icon(Icons.build),
            label: 'Taller',
          ),
        ],
      ),
    );
  }
}
