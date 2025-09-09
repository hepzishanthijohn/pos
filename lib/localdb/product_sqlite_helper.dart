import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

class ProductSQLiteHelper {
  static final ProductSQLiteHelper _instance = ProductSQLiteHelper._internal();
  factory ProductSQLiteHelper() => _instance;
  ProductSQLiteHelper._internal();

  Database? _db;
  bool _isInitialized = false;

  /// Ensure DB is initialized
  Future<void> _ensureDbInitialized() async {
    if (_isInitialized && _db != null) return;

    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'products.db');
    _db = sqlite3.open(dbPath);

    _db!.execute('''
      CREATE TABLE IF NOT EXISTS products (
        id INTEGER PRIMARY KEY,
        display_name TEXT,
        list_price REAL,
        qty_available REAL,
        default_code TEXT,
        category_id INTEGER,
        category_name TEXT,
        tax_id INTEGER,
        tax_name TEXT,
        synced_at TEXT
      );
    ''');

    _isInitialized = true;
  }

  /// Reduce stock after order
  Future<void> reduceStock(int productId, double quantity) async {
    await _ensureDbInitialized();
    try {
      _db!.execute('BEGIN TRANSACTION;');
      _db!.execute(
        '''
        UPDATE products
        SET qty_available = CASE 
                              WHEN qty_available >= ? THEN qty_available - ? 
                              ELSE 0 
                            END
        WHERE id = ?;
        ''',
        [quantity, quantity, productId],
      );
      _db!.execute('COMMIT;');
    } catch (e) {
      _db!.execute('ROLLBACK;');
      print('⚠️ Failed to reduce stock: $e');
    }
  }

  /// Fetch all products
  Future<List<Map<String, dynamic>>> fetchProducts() async {
    await _ensureDbInitialized();
    final result = _db!.select('SELECT * FROM products;');
    return result.map(_mapRowToProduct).toList();
  }

  /// Fetch products by category
  Future<List<Map<String, dynamic>>> fetchProductsByCategory(int categoryId) async {
    await _ensureDbInitialized();
    final result = _db!.select(
      'SELECT * FROM products WHERE category_id = ?;',
      [categoryId],
    );
    return result.map(_mapRowToProduct).toList();
  }

  /// Insert or update products (preserves local qty if exists)
  Future<void> insertProducts(List<Map<String, dynamic>> products) async {
    await _ensureDbInitialized();
    final db = _db!;
    db.execute('BEGIN TRANSACTION;');
    try {
      for (var product in products) {
        final id = product['id'];
        final existing = db.select('SELECT qty_available FROM products WHERE id = ?', [id]);
        double qtyToInsert = (product['qty_available'] ?? 0).toDouble();

        if (existing.isNotEmpty) {
          final localQty = existing.first['qty_available'];
          qtyToInsert = (localQty is num) ? localQty.toDouble() : qtyToInsert;
        }

        final categList = product['pos_categ_ids'];
        final category = (categList is List && categList.isNotEmpty && categList[0] is Map)
            ? categList[0] as Map<String, dynamic>
            : {'id': null, 'name': 'No Category'};

        final taxList = product['taxes_id'];
        final tax = (taxList is List && taxList.isNotEmpty && taxList[0] is Map)
            ? taxList[0] as Map<String, dynamic>
            : {'id': null, 'name': null};

        db.execute('''
          INSERT OR REPLACE INTO products (
            id, display_name, list_price, qty_available, default_code,
            category_id, category_name, tax_id, tax_name, synced_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, datetime('now'));
        ''', [
          id,
          product['display_name'] ?? 'Unnamed',
          product['list_price'] ?? 0.0,
          qtyToInsert,
          product['default_code'] ?? '',
          category['id'],
          category['name'],
          tax['id'],
          tax['name'],
        ]);
      }
      db.execute('COMMIT;');
    } catch (e) {
      db.execute('ROLLBACK;');
      print('⚠️ Insert products failed: $e');
    }
  }

  /// Map SQLite row to product map
  Map<String, dynamic> _mapRowToProduct(Row row) {
    return {
      'id': row['id'],
      'display_name': row['display_name'],
      'list_price': row['list_price'],
      'qty_available': row['qty_available'],
      'default_code': row['default_code'],
      'categ_id': {
        'id': row['category_id'],
        'name': row['category_name'],
      },
      'taxes_id': row['tax_id'] != null
          ? [
              {'id': row['tax_id'], 'name': row['tax_name']}
            ]
          : [],
      'synced_at': row['synced_at'],
    };
  }

  /// Full sync from server (overwrites local qty & price)
  Future<void> fullSyncProductsFromServer(List<Map<String, dynamic>> serverProducts) async {
    await _ensureDbInitialized();
    final db = _db!;
    db.execute('BEGIN TRANSACTION;');
    try {
      final serverIds = serverProducts.map((p) => p['id']).toList();

      // Delete local products not in server
      if (serverIds.isNotEmpty) {
        db.execute('DELETE FROM products WHERE id NOT IN (${serverIds.join(',')});');
      } else {
        db.execute('DELETE FROM products;');
      }

      // Insert / update
      for (var product in serverProducts) {
        final categList = product['pos_categ_ids'];
        final category = (categList is List && categList.isNotEmpty && categList[0] is Map)
            ? categList[0] as Map<String, dynamic>
            : {'id': null, 'name': 'No Category'};

        final taxList = product['taxes_id'];
        final tax = (taxList is List && taxList.isNotEmpty && taxList[0] is Map)
            ? taxList[0] as Map<String, dynamic>
            : {'id': null, 'name': null};

        db.execute('''
          INSERT INTO products (
            id, display_name, list_price, qty_available, default_code,
            category_id, category_name, tax_id, tax_name, synced_at
          )
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, datetime('now'))
          ON CONFLICT(id) DO UPDATE SET
            display_name = excluded.display_name,
            list_price = excluded.list_price,
            qty_available = excluded.qty_available,
            default_code = excluded.default_code,
            category_id = excluded.category_id,
            category_name = excluded.category_name,
            tax_id = excluded.tax_id,
            tax_name = excluded.tax_name,
            synced_at = datetime('now');
        ''', [
          product['id'],
          product['display_name'] ?? 'Unnamed',
          product['list_price'] ?? 0.0,
          product['qty_available'] ?? 0.0,
          product['default_code'] ?? '',
          category['id'],
          category['name'],
          tax['id'],
          tax['name'],
        ]);
      }

      db.execute('COMMIT;');
      print("✅ Full sync complete.");
    } catch (e) {
      db.execute('ROLLBACK;');
      print("⚠️ Full sync failed: $e");
    }
  }

  /// Clear all products
  Future<void> clearProducts() async {
    await _ensureDbInitialized();
    _db!.execute('DELETE FROM products;');
    print('✅ All product data cleared.');
  }

  /// Close DB
  void close() {
    _db?.dispose();
    _db = null;
    _isInitialized = false;
  }
}
