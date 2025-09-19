import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'product_sqlite_helper.dart';

class LocalShopPriceSQLiteHelper {
  static final LocalShopPriceSQLiteHelper _instance =
      LocalShopPriceSQLiteHelper._internal();
  factory LocalShopPriceSQLiteHelper() => _instance;
  LocalShopPriceSQLiteHelper._internal();

  Database? _db;
  bool _isInitialized = false;

  /// Initialize database
  Future<void> init() async {
    await _ensureDbInitialized();
  }

  Future<Database> getDatabase() async {
    await _ensureDbInitialized();
    return _db!;
  }

  /// Ensure DB initialized + create table
  Future<void> _ensureDbInitialized() async {
    if (_isInitialized && _db != null) return;

    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'local_prices.db');
    _db = sqlite3.open(dbPath);
    print("🗂 DB Path: $dbPath");

    _db!.execute('''
      CREATE TABLE IF NOT EXISTS local_prices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        product_name TEXT,
        product_code TEXT NOT NULL UNIQUE,
        original_price REAL,
        local_shop_price REAL,
        updated INTEGER DEFAULT 1,
        pending_sync INTEGER DEFAULT 0
      );
    ''');

    _isInitialized = true;
  }

  /// Populate local prices from ProductSQLiteHelper
  Future<void> populateFromProducts() async {
    await _ensureDbInitialized();
    final products = await ProductSQLiteHelper().fetchProducts();

    final db = _db!;
    db.execute('BEGIN TRANSACTION;');
    try {
      for (var product in products) {
        final productId = product['id'] as int;
        final productName = product['name'] as String? ?? 'Unnamed';
        final productCode = product['default_code'] as String? ?? '';
        final originalPrice = product['list_price'] is num
            ? (product['list_price'] as num).toDouble()
            : 0.0;
        final localShopPrice = originalPrice;

        db.execute('''
          INSERT INTO local_prices (
            product_id, product_name, product_code, original_price, local_shop_price, updated, pending_sync
          ) VALUES (?, ?, ?, ?, ?, 1, 0)
          ON CONFLICT(product_code) DO UPDATE SET
            original_price = excluded.original_price,
            local_shop_price = excluded.local_shop_price,
            updated = 1;
        ''', [
          productId,
          productName,
          productCode,
          originalPrice,
          localShopPrice,
        ]);
      }
      db.execute('COMMIT;');
      print('✅ Local shop prices populated from products.');
    } catch (e) {
      db.execute('ROLLBACK;');
      print('❌ Failed to populate local shop prices: $e');
    }
  }

  /// Insert or update a local shop price
  Future<void> setLocalShopPrice({
    required int productId,
    required String productName,
    required String productCode,
    required double originalPrice,
    required double newLocalShopPrice,
  }) async {
    await _ensureDbInitialized();
    final db = _db!;

    db.execute('''
      INSERT INTO local_prices (
        product_id, product_name, product_code, original_price, local_shop_price, updated, pending_sync
      ) VALUES (?, ?, ?, ?, ?, 1, 1)
      ON CONFLICT(product_code) DO UPDATE SET
        original_price = excluded.original_price,
        local_shop_price = excluded.local_shop_price,
        updated = 1,
        pending_sync = 1;
    ''', [
      productId,
      productName,
      productCode,
      originalPrice,
      newLocalShopPrice,
    ]);
  }

  /// Get a single price record by Product Code
  Future<Map<String, dynamic>?> getLocalPriceByProductCode(
      String productCode) async {
    await _ensureDbInitialized();
    final result = _db!.select(
      'SELECT * FROM local_prices WHERE product_code = ?;',
      [productCode],
    );
    return result.isNotEmpty ? result.first : null;
  }

  /// Fetch all prices
  Future<List<Map<String, dynamic>>> fetchAllLocalPrices() async {
    await _ensureDbInitialized();
    final result = _db!.select('SELECT * FROM local_prices;');
    return result.toList();
  }

  /// Fetch only updated prices (updated = 1)
  Future<List<Map<String, dynamic>>> fetchUpdatedLocalPrices() async {
    await _ensureDbInitialized();
    final result =
        _db!.select('SELECT * FROM local_prices WHERE updated = 1;');
    return result.toList();
  }

  /// Fetch only pending sync prices
  Future<List<Map<String, dynamic>>> fetchPendingSyncPrices() async {
    await _ensureDbInitialized();
    final result = _db!.select(
      'SELECT product_id, local_shop_price FROM local_prices WHERE pending_sync = 1;',
    );
    return result.toList();
  }

  /// Clear pending_sync flag after syncing
  Future<void> clearPendingSync() async {
    await _ensureDbInitialized();
    _db!.execute('UPDATE local_prices SET pending_sync = 0 WHERE pending_sync = 1;');
  }

  /// Get DB path
  Future<String> getDbPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, 'local_prices.db');
  }

  /// Delete local_prices.db
  Future<void> deleteLocalPricesDb() async {
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'local_prices.db');

    try {
      final file = File(dbPath);
      if (await file.exists()) {
        await file.delete();
        print('🗑 Deleted local_prices.db successfully.');
      } else {
        print('ℹ No local_prices.db found to delete.');
      }

      _db?.dispose();
      _db = null;
      _isInitialized = false;
    } catch (e) {
      print('❌ Failed to delete local_prices.db: $e');
    }
  }

  /// Close DB
  void close() {
    _db?.dispose();
    _db = null;
    _isInitialized = false;
  }
}
