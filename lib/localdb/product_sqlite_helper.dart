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

  Future<void> init() async {
    await _ensureDbInitialized();
  }

  /// Ensure DB is initialized
  Future<void> _ensureDbInitialized() async {
    if (_isInitialized && _db != null) return;

    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'products.db');

    print("📂 Product DB Path: $dbPath");
    _db = sqlite3.open(dbPath);

 _db!.execute('''
  CREATE TABLE IF NOT EXISTS products (
    id INTEGER PRIMARY KEY,
    name TEXT,
    list_price REAL,
    shop_price REAL,
    is_shopPrice_synced INTEGER,
    qty_available REAL,
    default_code TEXT,
    category_id INTEGER,
    category_name TEXT,
    tax_id INTEGER,
    tax_name TEXT,
    uom_id INTEGER,
    uom_name TEXT,
    synced_at TEXT
  );
''');
try {
  _db!.execute('ALTER TABLE products ADD COLUMN is_shopPrice_synced INTEGER DEFAULT 0;');
} catch (_) {}

    // Ensure all columns exist for backward compatibility
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN name TEXT;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN list_price REAL;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN shop_price REAL;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN qty_available REAL;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN default_code TEXT;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN category_id INTEGER;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN category_name TEXT;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN tax_id INTEGER;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN tax_name TEXT;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN synced_at TEXT;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN uom_id INTEGER;');
    } catch (_) {}
    try {
      _db!.execute('ALTER TABLE products ADD COLUMN uom_name TEXT;');
    } catch (_) {}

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

      final category = (product['pos_categ_ids'] is List && product['pos_categ_ids'].isNotEmpty)
          ? product['pos_categ_ids'][0] as Map<String, dynamic>
          : {'id': null, 'name': null};

      final taxList = product['taxes_id'];
      final tax = (taxList is List && taxList.isNotEmpty && taxList[0] is Map)
          ? taxList[0] as Map<String, dynamic>
          : {'id': null, 'name': null};

      final uomList = product['uom_id'];
      final uom = (uomList is List && uomList.isNotEmpty && uomList[0] is Map)
          ? uomList[0] as Map<String, dynamic>
          : {'id': null, 'name': null};

    db.execute('''
  INSERT OR REPLACE INTO products (
    id, name, list_price, shop_price, is_shopPrice_synced, qty_available, default_code,
    category_id, category_name, tax_id, tax_name, uom_id, uom_name, synced_at
  ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, datetime('now'));
''', [
  id,
  product['display_name'] ?? 'Unnamed',
  product['list_price'] ?? 0.0,
  product['shop_price'] ?? 0.0,
  product['is_shopPrice_synced'] ?? 0,
  qtyToInsert,
  product['default_code'] ?? '',
  category['id'],
  category['name'],
  tax['id'],
  tax['name'],
  uom['id'],
  uom['name'],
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
    'name': row['name'],
    'list_price': row['list_price'],
    'shop_price': row['shop_price'],
    'is_shopPrice_synced': row['is_shopPrice_synced'],
    'qty_available': row['qty_available'],
    'default_code': row['default_code'],
    'pos_categ_ids': {
      'id': row['category_id'],
      'name': row['category_name'] == 'No Category' ? null : row['category_name'],
    },
    'taxes_id': row['tax_id'] != null
        ? [
            {'id': row['tax_id'], 'name': row['tax_name']}
          ]
        : [],
    'uom_id': row['uom_id'] != null
        ? [
            {'id': row['uom_id'], 'name': row['uom_name']}
          ]
        : [],
    'synced_at': row['synced_at'],
  };
}

  /// Full sync from server (overwrites local qty, price, shop_price)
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

      // Insert / update all products
      for (var product in serverProducts) {
        final category = (product['pos_categ_ids'] is List && product['pos_categ_ids'].isNotEmpty)
            ? product['pos_categ_ids'][0] as Map<String, dynamic>
            : {'id': null, 'name': null};

        final taxList = product['taxes_id'];
        final tax = (taxList is List && taxList.isNotEmpty && taxList[0] is Map)
            ? taxList[0] as Map<String, dynamic>
            : {'id': null, 'name': null};

        final uomList = product['uom_id'];
        final uom = (uomList is List && uomList.isNotEmpty && uomList[0] is Map)
            ? uomList[0] as Map<String, dynamic>
            : {'id': null, 'name': null};

      // Check if product exists and has unsynced local changes
      final existing = db.select('SELECT is_shopPrice_synced FROM products WHERE id = ?', [product['id']]);
      final hasUnsyncedChanges = existing.isNotEmpty && existing.first['is_shopPrice_synced'] == 1;

      db.execute('''
  INSERT INTO products (
    id, name, list_price, shop_price, is_shopPrice_synced, qty_available, default_code,
    category_id, category_name, tax_id, tax_name, uom_id, uom_name, synced_at
  )
  VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, datetime('now'))
  ON CONFLICT(id) DO UPDATE SET
    name = excluded.name,
    list_price = excluded.list_price,
    shop_price = CASE WHEN ? THEN products.shop_price ELSE excluded.shop_price END,
    is_shopPrice_synced = CASE WHEN ? THEN products.is_shopPrice_synced ELSE excluded.is_shopPrice_synced END,
    qty_available = excluded.qty_available,
    default_code = excluded.default_code,
    category_id = excluded.category_id,
    category_name = excluded.category_name,
    tax_id = excluded.tax_id,
    tax_name = excluded.tax_name,
    uom_id = excluded.uom_id,
    uom_name = excluded.uom_name,
    synced_at = datetime('now');
''', [
  product['id'],
  product['name'] ?? 'Unnamed',
  product['list_price'] ?? 0.0,
  product['shop_price'] ?? 0.0,
  product['is_shopPrice_synced'] ?? 0,
  product['qty_available'] ?? 0.0,
  product['default_code'] ?? '',
  category['id'],
  category['name'],
  tax['id'],
  tax['name'],
  uom['id'],
  uom['name'],
  hasUnsyncedChanges, // For shop_price preservation
  hasUnsyncedChanges, // For is_shopPrice_synced preservation
]);
      }

      db.execute('COMMIT;');
      print("✅ Full sync complete with shop_price.");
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



// PORTION OF EDIT IN THE LOCAL SHOP PRICE 
Future<void> updateLocalPrice(int productId, double newPrice) async {
  await _ensureDbInitialized();
  _db!.execute(
    '''
    UPDATE products
    SET shop_price = ?, is_shopPrice_synced = 1
    WHERE id = ?;
    ''',
    [newPrice, productId],
  );
}



// Fetch only unsynced shop prices
Future<List<Map<String, dynamic>>> getUnsyncedShopPrices() async {
  await _ensureDbInitialized();
  final result = _db!.select('SELECT * FROM products WHERE is_shopPrice_synced = 1;');
  return result.map(_mapRowToProduct).toList();
}

// Mark a product's shop price as synced
Future<void> markShopPriceAsSynced(int productId) async {
  await _ensureDbInitialized();
  _db!.execute(
    '''
    UPDATE products
    SET is_shopPrice_synced = 0
    WHERE id = ?;
    ''',
    [productId],
  );
}



  /// Close DB
  void close() {
    _db?.dispose();
    _db = null;
    _isInitialized = false;
  }
}
