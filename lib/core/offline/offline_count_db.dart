import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Registro encolado localmente cuando falla el Wi-Fi en zonas internas del almacén.
class PendingCountScan {
  const PendingCountScan({
    required this.id,
    required this.countId,
    required this.catalogItemId,
    required this.itemName,
    required this.sku,
    required this.countedQty,
    this.shelfLocation,
    required this.idempotencyKey,
    required this.createdAt,
  });

  final int id;
  final String countId;
  final String catalogItemId;
  final String itemName;
  final String sku;
  final String countedQty; // Almacenado como texto exacto para Decimal
  final String? shelfLocation;
  final String idempotencyKey;
  final DateTime createdAt;
}

/// Base de datos SQLite con Drift para resiliencia offline en conteo físico.
class OfflineCountDatabase extends GeneratedDatabase {
  OfflineCountDatabase() : super(_openConnection());

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  bool _initialized = false;

  Future<void> _ensureTable() async {
    if (_initialized) return;
    await customStatement('''
      CREATE TABLE IF NOT EXISTS pending_count_scans (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        count_id TEXT NOT NULL,
        catalog_item_id TEXT NOT NULL,
        item_name TEXT NOT NULL,
        sku TEXT NOT NULL,
        counted_qty TEXT NOT NULL,
        shelf_location TEXT,
        idempotency_key TEXT NOT NULL UNIQUE,
        created_at TEXT NOT NULL
      )
    ''');
    _initialized = true;
  }

  Future<int> enqueueScan({
    required String countId,
    required String catalogItemId,
    required String itemName,
    required String sku,
    required String countedQty,
    String? shelfLocation,
    required String idempotencyKey,
  }) async {
    await _ensureTable();
    return customInsert(
      '''
      INSERT OR REPLACE INTO pending_count_scans
        (count_id, catalog_item_id, item_name, sku, counted_qty, shelf_location, idempotency_key, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      variables: [
        Variable.withString(countId),
        Variable.withString(catalogItemId),
        Variable.withString(itemName),
        Variable.withString(sku),
        Variable.withString(countedQty),
        shelfLocation != null
            ? Variable.withString(shelfLocation)
            : const Variable<String>(null),
        Variable.withString(idempotencyKey),
        Variable.withString(DateTime.now().toIso8601String()),
      ],
    );
  }

  Future<List<PendingCountScan>> getPendingScans(String countId) async {
    await _ensureTable();
    final rows = await customSelect(
      'SELECT * FROM pending_count_scans WHERE count_id = ? ORDER BY id ASC',
      variables: [Variable.withString(countId)],
    ).get();

    return rows
        .map(
          (row) => PendingCountScan(
            id: row.read<int>('id'),
            countId: row.read<String>('count_id'),
            catalogItemId: row.read<String>('catalog_item_id'),
            itemName: row.read<String>('item_name'),
            sku: row.read<String>('sku'),
            countedQty: row.read<String>('counted_qty'),
            shelfLocation: row.readNullable<String>('shelf_location'),
            idempotencyKey: row.read<String>('idempotency_key'),
            createdAt: DateTime.parse(row.read<String>('created_at')),
          ),
        )
        .toList();
  }

  Future<void> removeScan(int id) async {
    await _ensureTable();
    await customUpdate(
      'DELETE FROM pending_count_scans WHERE id = ?',
      variables: [Variable.withInt(id)],
    );
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'paomar_offline_queue.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}

final offlineCountDbProvider = Provider<OfflineCountDatabase>((ref) {
  final db = OfflineCountDatabase();
  ref.onDispose(db.close);
  return db;
});
