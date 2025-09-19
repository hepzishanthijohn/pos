import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

class HeldOrderSQLiteHelper {
  static final HeldOrderSQLiteHelper instance = HeldOrderSQLiteHelper._privateConstructor();
  static Database? _db;
  String? _dbPath;

  String? get dbPath => _dbPath;

  HeldOrderSQLiteHelper._privateConstructor();

  Future<void> init() async {
    if (_db != null) return;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'appdata.db');
    _dbPath = path;
    _db = sqlite3.open(path);

    _db!.execute('''
      CREATE TABLE IF NOT EXISTS held_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        hold_id TEXT UNIQUE,
        customer_id INTEGER,
        customer_name TEXT,
        customer_phone TEXT,
        subtotal REAL,
        total_gst REAL,
        total_amount REAL,
        sgst_amount REAL,
        cgst_amount REAL,
        total_tax_amount REAL,
        shop_owner_id TEXT,
        pos_id INTEGER,
        shop_code TEXT,
        shop_session_id TEXT,
        session_state INTEGER,
        pos_config TEXT,
        cart TEXT,
        timestamp TEXT
      );
    ''');
  }

  Future<void> saveHeldOrder({
    required String holdId,
    required int? customerId,
    required String customerName,
    required String customerPhone,
    required double subtotal,
    required double totalGst,
    required double totalAmount,
    required double sgstAmount,
    required double cgstAmount,
    required double totalTaxAmount,
    required String? shopOwnerId,
    required int posId,
    required String shopCode,
    required String shopSessionId,
    required bool sessionState,
    required Map<String, dynamic> posConfig,
    required List<Map<String, dynamic>> cart,
  }) async {
    if (_db == null) throw Exception("DB not initialized");
    _db!.execute('''
      INSERT OR REPLACE INTO held_orders (
        hold_id, customer_id, customer_name, customer_phone, subtotal, total_gst, total_amount,
        sgst_amount, cgst_amount, total_tax_amount, shop_owner_id, pos_id, shop_code,
        shop_session_id, session_state, pos_config, cart, timestamp
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''', [
      holdId,
      customerId,
      customerName,
      customerPhone,
      subtotal,
      totalGst,
      totalAmount,
      sgstAmount,
      cgstAmount,
      totalTaxAmount,
      shopOwnerId,
      posId,
      shopCode,
      shopSessionId,
      sessionState ? 1 : 0,
      jsonEncode(posConfig),
      jsonEncode(cart),
      DateTime.now().toIso8601String(),
    ]);
  }

  List<Map<String, dynamic>> getHeldOrders() {
    if (_db == null) throw Exception("DB not initialized");
    final result = _db!.select('SELECT * FROM held_orders ORDER BY timestamp DESC');
    return result.map((row) => {
      'id': row['id'],
      'hold_id': row['hold_id'],
      'customer_id': row['customer_id'],
      'customer_name': row['customer_name'],
      'customer_phone': row['customer_phone'],
      'subtotal': row['subtotal'],
      'total_gst': row['total_gst'],
      'total_amount': row['total_amount'],
      'sgst_amount': row['sgst_amount'],
      'cgst_amount': row['cgst_amount'],
      'total_tax_amount': row['total_tax_amount'],
      'shop_owner_id': row['shop_owner_id'],
      'pos_id': row['pos_id'],
      'shop_code': row['shop_code'],
      'shop_session_id': row['shop_session_id'],
      'session_state': row['session_state'] == 1,
      'pos_config': jsonDecode(row['pos_config']),
      'cart': jsonDecode(row['cart']),
      'timestamp': row['timestamp'],
    }).toList();
  }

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
      'subtotal': row['subtotal'],
      'total_gst': row['total_gst'],
      'total_amount': row['total_amount'],
      'sgst_amount': row['sgst_amount'],
      'cgst_amount': row['cgst_amount'],
      'total_tax_amount': row['total_tax_amount'],
      'shop_owner_id': row['shop_owner_id'],
      'pos_id': row['pos_id'],
      'shop_code': row['shop_code'],
      'shop_session_id': row['shop_session_id'],
      'session_state': row['session_state'] == 1,
      'pos_config': jsonDecode(row['pos_config']),
      'cart': jsonDecode(row['cart']),
      'timestamp': row['timestamp'],
    };
  }

  Future<void> deleteHeldOrder(String holdId) async {
    if (_db == null) throw Exception("DB not initialized");
    _db!.execute('DELETE FROM held_orders WHERE hold_id = ?', [holdId]);
  }
}
