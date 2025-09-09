import 'dart:async';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class CloseSessionSQLiteHelper {
  static final CloseSessionSQLiteHelper instance =
      CloseSessionSQLiteHelper._internal();
  factory CloseSessionSQLiteHelper() => instance;
  CloseSessionSQLiteHelper._internal();

  Database? _db;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized && _db != null) return;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'close_sessions.db');
    _db = sqlite3.open(path);

    _db!.execute('''
      CREATE TABLE IF NOT EXISTS close_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        pos_id INTEGER NOT NULL,
        session_id TEXT NOT NULL,
        closed_at TEXT NOT NULL,
        closed_by TEXT NOT NULL,   -- 🔹 New column
        expected_cash REAL NOT NULL,
        counted_cash REAL NOT NULL,
        cash_difference REAL NOT NULL,
        expected_bank REAL NOT NULL,
        expected_card REAL NOT NULL,
        total_sales_amount REAL NOT NULL,
        total_orders_count INTEGER NOT NULL,
        notes TEXT,
        synced INTEGER DEFAULT 0
      );
    ''');

    _initialized = true;
  }

  Future<void> insertCloseSession({
    required int posId,
    required String sessionId,
    required String closedBy, // 🔹 Added
    required double expectedCash,
    required double countedCash,
    required double cashDifference,
    required double expectedBank,
    required double expectedCard,
    required double totalSalesAmount,
    required int totalOrdersCount,
    String notes = '',
    String? closedAt, // optional, defaults to now
    int synced = 0,
  }) async {
    await init();
    final now = closedAt ?? DateTime.now().toIso8601String();
    _db!.execute('''
      INSERT INTO close_sessions (
        pos_id, session_id, closed_at, closed_by, expected_cash,
        counted_cash, cash_difference, expected_bank, expected_card,
        total_sales_amount, total_orders_count, notes, synced
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ''', [
      posId,
      sessionId,
      now,
      closedBy, // 🔹 store closed_by
      expectedCash,
      countedCash,
      cashDifference,
      expectedBank,
      expectedCard,
      totalSalesAmount,
      totalOrdersCount,
      notes,
      synced,
    ]);
  }

  Future<Map<String, dynamic>?> getLastClosedSession() async {
    await init();
    final results = _db!.select(
      'SELECT * FROM close_sessions ORDER BY closed_at DESC LIMIT 1;',
    );

    if (results.isNotEmpty) {
      final row = results.first;
      return {
        'id': row['id'],
        'pos_id': row['pos_id'],
        'session_id': row['session_id'],
        'closed_at': row['closed_at'],
        'closed_by': row['closed_by'], // 🔹 include closed_by
        'expected_cash': row['expected_cash'],
        'counted_cash': row['counted_cash'],
        'cash_difference': row['cash_difference'],
        'expected_bank': row['expected_bank'],
        'expected_card': row['expected_card'],
        'total_sales_amount': row['total_sales_amount'],
        'total_orders_count': row['total_orders_count'],
        'notes': row['notes'],
        'synced': row['synced'],
      };
    }
    return null;
  }

  // Fetch history of closed sessions
  Future<List<Map<String, dynamic>>> fetchAllCloseSessions() async {
    await init();
    final results =
        _db!.select('SELECT * FROM close_sessions ORDER BY closed_at DESC;');
    return results.map((row) => {
          'id': row['id'],
          'pos_id': row['pos_id'],
          'session_id': row['session_id'],
          'closed_at': row['closed_at'],
          'closed_by': row['closed_by'], // 🔹 include closed_by
          'expected_cash': row['expected_cash'],
          'counted_cash': row['counted_cash'],
          'cash_difference': row['cash_difference'],
          'expected_bank': row['expected_bank'],
          'expected_card': row['expected_card'],
          'total_sales_amount': row['total_sales_amount'],
          'total_orders_count': row['total_orders_count'],
          'notes': row['notes'],
          'synced': row['synced'],
        }).toList();
  }

  Future<String> getDbPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, 'close_sessions.db');
  }

Future<List<Map<String, dynamic>>> getDailyOrderSummary() async {
  await init();
  final results = _db!.select('''
    SELECT
      DATE(closed_at) AS day,
      COUNT(session_id) AS sessions_count,
      SUM(total_sales_amount) AS total_sales,
      SUM(total_orders_count) AS total_orders,
      SUM(expected_cash) AS total_expected_cash,
      SUM(counted_cash) AS total_counted_cash
    FROM close_sessions
    GROUP BY day
    ORDER BY day DESC;
  ''');

  return results.map((row) => {
        'day': row['day'],
        'sessions_count': row['sessions_count'],
        'total_sales': row['total_sales'],
        'total_orders': row['total_orders'],
        'total_expected_cash': row['total_expected_cash'],
        'total_counted_cash': row['total_counted_cash'],
      }).toList();
}

Future<void> deleteDatabaseFile() async {
    // Close connection first
    close();

    final dbPath = await getDbPath();
    final dbFile = File(dbPath);

    if (await dbFile.exists()) {
      await dbFile.delete();
      print('✅ Database file deleted!');
    } else {
      print('⚠️ Database file not found.');
    }
}

  void close() {
    _db?.dispose();
    _db = null;
    _initialized = false;
  }
}
