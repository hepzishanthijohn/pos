import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:uuid/uuid.dart';

class posConfigSQLiteHelper {
  static final posConfigSQLiteHelper instance = posConfigSQLiteHelper._privateConstructor();
  static Database? _db;

  posConfigSQLiteHelper._privateConstructor();

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  Future<Database> _initDB() async {
    final documentsDir = await getApplicationDocumentsDirectory();
    final path = p.join(documentsDir.path, 'posconfig.db');
    final db = sqlite3.open(path);

    db.execute('''
      CREATE TABLE IF NOT EXISTS pos_config (
        id INTEGER PRIMARY KEY,
        name TEXT,
        shop_phone_no TEXT,
        shop_code TEXT,
        shop_addrs TEXT,
        last_session_closing_cash REAL,
        last_session_closing_date TEXT,
        current_session_state INTEGER,
        shop_gst_no TEXT,
        shop_admin_ids TEXT, 
        shop_owner_name TEXT,
        session_id TEXT          
      )
    ''');
    return db;
  }

  Future<void> insertConfigs(List<Map<String, dynamic>> configs) async {
    final db = await database;

    // Fetch existing session states before clearing
    Map<int, int> existingStates = {};
    final existing = db.select('SELECT id, current_session_state FROM pos_config');
    for (final row in existing) {
      existingStates[row['id'] as int] = row['current_session_state'] as int;
    }

    // Clear existing configs to avoid duplicates if API returns the same data
    db.execute('DELETE FROM pos_config');

    for (final config in configs) {
      int localSessionState = existingStates[config['id']] ?? 0;

      String shopAdminIdsJson = jsonEncode(config['shop_admin_ids']);
      String shopOwnerName = '';
      final dynamic adminIds = config['shop_admin_ids'];
      if (adminIds is List && adminIds.isNotEmpty && adminIds.first is Map) {
        final ownerMap = adminIds.first as Map;
        shopOwnerName = ownerMap['name']?.toString() ?? 'Unknown';
      } else {
        shopOwnerName = 'Unknown';
      }

      db.execute('''
        INSERT OR REPLACE INTO pos_config (
          id, name, shop_phone_no, shop_code, shop_addrs, last_session_closing_cash,
          last_session_closing_date, current_session_state, shop_gst_no,
          shop_admin_ids, shop_owner_name, session_id
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''', [
        int.tryParse(config['id'].toString()) ?? 0,
        config['name']?.toString() ?? '',
        config['shop_phone_no']?.toString() ?? '',
        config['shop_code']?.toString() ?? '',
        config['shop_addrs']?.toString() ?? '',
        double.tryParse(config['last_session_closing_cash'].toString()) ?? 0.0,
        config['last_session_closing_date']?.toString() ?? '',
        localSessionState,
        config['shop_gst_no']?.toString() ?? '',
        shopAdminIdsJson,
        shopOwnerName,
        config['session_id']?.toString(),
      ]);
    }
  }


  Future<List<Map<String, dynamic>>> getAllConfigs() async {
    final db = await database;
    final result = db.select('SELECT * FROM pos_config');

    return result.map((row) {
      return {
        'id': row['id'],
        'name': row['name'],
        'shop_phone_no': row['shop_phone_no'],
        'shop_code': row['shop_code'],
        'shop_addrs': row['shop_addrs'],
        'last_session_closing_cash': row['last_session_closing_cash'],
        'last_session_closing_date': row['last_session_closing_date'],
        'current_session_state': row['current_session_state'],
        'shop_gst_no': row['shop_gst_no'],
        'shop_admin_ids': row['shop_admin_ids'],
        'shop_owner_name': row['shop_owner_name'],
        'session_id': row['session_id']
      };
    }).toList();
  }

Future<Map<String, dynamic>?> getConfigById(int id) async {
  final db = await database;
  final result = db.select('SELECT * FROM pos_config WHERE id = ? LIMIT 1', [id]);
  if (result.isEmpty) return null;
  final row = result.first;
  return {
    'id': row['id'],
    'name': row['name'],
    'shop_code': row['shop_code'], // ✅ added
    'current_session_state': row['current_session_state'],
    'session_id': row['session_id'],
  };
}

  Future<void> clearConfigs() async {
    final db = await database;
    db.execute('DELETE FROM pos_config');
  }

  Future<void> clearSessionId(int posId) async {
    final db = await database;
    db.execute(
      'UPDATE pos_config SET session_id = NULL WHERE id = ?',
      [posId],
    );
  }

  Future<void> printLocalPOSConfigs() async {
    final configs = await getAllConfigs();
    for (var config in configs) {
      print(config);
    }
  }

  Future<void> updateSessionId(int posId, String? sessionId) async {
    final db = await database;
    db.execute(
      'UPDATE pos_config SET session_id = ? WHERE id = ?',
      [sessionId, posId],
    );
  }

  Future<String?> getSessionId(int posId) async {
    final db = await database;
    final result = db.select('SELECT session_id FROM pos_config WHERE id = ? LIMIT 1', [posId]);
    if (result.isNotEmpty && result.first['session_id'] != null) {
      return result.first['session_id'] as String?;
    }
    return null;
  }

  Future<void> updateSessionState(int id, int state) async {
    final db = await database;
    db.execute(
      'UPDATE pos_config SET current_session_state = ? WHERE id = ?',
      [state, id],
    );
  }

  Future<void> updateClosingCashAndDate(int id, double cash, DateTime date) async {
    final db = await database;
    final dateString = date.toIso8601String();
    db.execute(
      'UPDATE pos_config SET last_session_closing_cash = ?, last_session_closing_date = ? WHERE id = ?',
      [cash, dateString, id],
    );
  }

  Future<void> deleteDatabaseFile() async {
    final documentsDir = await getApplicationDocumentsDirectory();
    final path = p.join(documentsDir.path, 'posconfig.db');
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
      print('✅ posconfig.db deleted successfully.');
    } else {
      print('ℹ️ posconfig.db not found at: $path');
    }
  }

  Future<void> deleteAllConfigs() async {
    final db = await database;
    db.execute('DELETE FROM pos_config');
  }

  Future<void> closeDatabase() async {
    if (_db != null) {
      _db!.dispose();
      _db = null;
    }
  }

Future<void> openNewSessionLocally(int posId) async {
  final db = await database;

  // 1. Get the current shop code and last session ID.
  final config = await getConfigById(posId);
  final String shopCode = config?['shop_code']?.toString() ?? 'SHOP';
  final String? lastSessionId = await getSessionId(posId);
  
  // 2. Determine the next session number.
  int nextNumber = 1;
  if (lastSessionId != null && lastSessionId.startsWith(shopCode)) {
    final parts = lastSessionId.split('_');
    if (parts.length == 2) {
      final numPart = int.tryParse(parts[1]);
      if (numPart != null) {
        nextNumber = numPart + 1;
      }
    }
  }

  // 3. Format the new session ID.
  final String newSessionId = "${shopCode}_${nextNumber.toString().padLeft(2, '0')}";

  // 4. Update the database.
  db.execute(
    'UPDATE pos_config SET current_session_state = ?, session_id = ? WHERE id = ?',
    [1, newSessionId, posId],
  );

  print('✅ Local session opened for POS ID: $posId with Session ID: $newSessionId');
}
  Future<void> closeSessionLocally(int posId) async {
    final db = await database;
    db.execute(
      'UPDATE pos_config SET current_session_state = ?, session_id = NULL WHERE id = ?',
      [0, posId],
    );
    print('❌ Local session closed for POS ID: $posId');
  }


  Future<void> _checkSessionStatus() async {
  // Assuming the POS ID is 1 for this example.
  const int posId = 1; 

  // Call the method to retrieve the session ID from the local database.
  final String? sessionId = await posConfigSQLiteHelper.instance.getSessionId(posId);

  if (sessionId != null) {
    print('✅ A session is currently open with ID: $sessionId');
    // You can now use this sessionId for other operations in your app.
  } else {
    print('❌ No session is currently open for POS ID: $posId');
  }
}

Future<String> getDatabasePath() async {
  final documentsDir = await getApplicationDocumentsDirectory();
  final path = p.join(documentsDir.path, 'posconfig.db');
  return path;
}
}