import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

class LocalShopPriceSQLiteHelper {
  static final LocalShopPriceSQLiteHelper _instance =
      LocalShopPriceSQLiteHelper._internal();
  factory LocalShopPriceSQLiteHelper() => _instance;
  LocalShopPriceSQLiteHelper._internal();

  Database? _db;
  bool _isInitialized = false;


Future<Database> getDatabase() async {
  await _ensureDbInitialized();
  return _db!;
}
  /// Ensure database initialized + create table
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

  /// Insert or update local shop price (sets updated=1 for manual changes)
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
        product_id, product_name, product_code, original_price, local_shop_price, updated
      ) VALUES (?, ?, ?, ?, ?, 1)
      ON CONFLICT(product_code) DO UPDATE SET
        original_price = excluded.original_price,
        local_shop_price = excluded.local_shop_price,
        updated = 1;
    ''', [
      productId,
      productName,
      productCode,
      originalPrice,
      newLocalShopPrice,
    ]);
  }

  /// Get a single price record by Product Code
  Future<Map<String, dynamic>?> getLocalPriceByProductCode(String productCode) async {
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

  /// Fetch only updated products (updated flag = 1)
  Future<List<Map<String, dynamic>>> fetchUpdatedLocalPrices() async {
    await _ensureDbInitialized();
    final result =
        _db!.select('SELECT * FROM local_prices WHERE updated = 1;');
    return result.toList();
  }

  /// Clear updated flag after sync
 

  Future<String> getDbPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, 'local_prices.db');
  }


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

    // Reset instance variables
    _db?.dispose();
    _db = null;
    _isInitialized = false;

  } catch (e) {
    print('❌ Failed to delete local_prices.db: $e');
  }
}

/// Fetch only prices where pending_sync = 1
Future<List<Map<String, dynamic>>> fetchPendingSyncPrices() async {
  await _ensureDbInitialized();
  final result = _db!.select(
    'SELECT product_id, local_shop_price FROM local_prices WHERE pending_sync = 1;'
  );
  return result.toList();
}


  void close() {
    _db?.dispose();
    _db = null;
    _isInitialized = false;
  }
}
