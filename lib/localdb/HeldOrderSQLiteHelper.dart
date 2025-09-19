import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

class HeldOrderSQLiteHelper {
  static final HeldOrderSQLiteHelper instance = HeldOrderSQLiteHelper._privateConstructor();
  static Database? _db;
  String? _dbPath;

  String? get dbPath => _dbPath; // Expose DB path if needed

  HeldOrderSQLiteHelper._privateConstructor();

  /// Initialize the database
  Future<void> init() async {
    if (_db != null) return;

    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'appdata.db');
    _dbPath = path;

    _db = sqlite3.open(path);

    // Create table with only the fields we need
    _db!.execute('''
      CREATE TABLE IF NOT EXISTS held_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        hold_id TEXT UNIQUE,
        customer_id INTEGER,
        customer_name TEXT,
        customer_phone TEXT,
        cart TEXT,
        timestamp TEXT
      );
    ''');

    // Add total_amount column if it doesn't exist (for migration)
    try {
      _db!.execute('ALTER TABLE held_orders ADD COLUMN total_amount REAL');
    } catch (e) {
      // Column already exists, ignore
    }
  }

  /// Save a held order
  Future<void> saveHeldOrder({
    required String holdId,
    required int? customerId,
    required String customerName,
    required String customerPhone,
    required List<Map<String, dynamic>> cart,
    required double totalAmount,
  }) async {
    if (_db == null) throw Exception("DB not initialized");

    _db!.execute('''
      INSERT OR REPLACE INTO held_orders (
        hold_id, customer_id, customer_name, customer_phone, cart, total_amount, timestamp
      ) VALUES (?, ?, ?, ?, ?, ?, ?)
    ''', [
      holdId,
      customerId,
      customerName,
      customerPhone,
      jsonEncode(cart),
      totalAmount,
      DateTime.now().toIso8601String(),
    ]);
  }

  /// Get all held orders
  List<Map<String, dynamic>> getHeldOrders() {
    if (_db == null) throw Exception("DB not initialized");

    final result = _db!.select('SELECT * FROM held_orders ORDER BY timestamp DESC');
    return result.map((row) => {
      'id': row['id'],
      'hold_id': row['hold_id'],
      'customer_id': row['customer_id'],
      'customer_name': row['customer_name'],
      'customer_phone': row['customer_phone'],
      'cart': jsonDecode(row['cart']),
      'total_amount': row['total_amount'],
      'timestamp': row['timestamp'],
    }).toList();
  }

  /// Get a held order by its hold_id
  Map<String, dynamic>? getHeldOrderById(String holdId) {
    if (_db == null) throw Exception("DB not initialized");

    final result = _db!.select('SELECT * FROM held_orders WHERE hold_id = ?', [holdId]);
    if (result.isEmpty) return null;

    final row = result.first;
    return {
      'id': row['id'],
      'hold_id': row['hold_id'],
      'customer_id': row['customer_id'],
      'customer_name': row['customer_name'],
      'customer_phone': row['customer_phone'],
      'cart': jsonDecode(row['cart']),
      'total_amount': row['total_amount'],
      'timestamp': row['timestamp'],
    };
  }

  /// Delete a held order by its hold_id
  Future<void> deleteHeldOrder(String holdId) async {
    if (_db == null) throw Exception("DB not initialized");
    _db!.execute('DELETE FROM held_orders WHERE hold_id = ?', [holdId]);
  }

  /// Clear all held orders
  Future<void> clearAllHeldOrders() async {
    if (_db == null) throw Exception("DB not initialized");
    _db!.execute('DELETE FROM held_orders');
  }

  /// Close database
  void close() {
    _db?.dispose();
    _db = null;
  }
}
