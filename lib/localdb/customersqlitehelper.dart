import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:rcspos/models/customer_model.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:http/http.dart' as http;

class Customersqlitehelper {
  static final Customersqlitehelper instance =
      Customersqlitehelper._privateConstructor();

  static Database? _db;
  String? _dbPath;

  Customersqlitehelper._privateConstructor();

  /// Initialize the local database
  Future<void> init() async {
    if (_db != null) return;

    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'customers.db');
    print("🗂 DB Path: $path");

    _dbPath = path;
    _db = sqlite3.open(path);

    print("✅ DB opened");

    // Create table with NOT NULL constraint and DEFAULT 1 on is_synced
    _db!.execute('''
     CREATE TABLE IF NOT EXISTS customers (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      remote_id INTEGER,
      name TEXT NOT NULL,
      email TEXT,
      phone TEXT UNIQUE,
      contact_address TEXT,
      company_type TEXT,
      is_synced INTEGER NOT NULL DEFAULT 1,
      synced_at TEXT
    );
    ''');

    print("✅ customers table created (if not exists)");

    // Fix any existing NULL values in is_synced
    await normalizeIsSynced();
  }

  /// Normalize is_synced values:
  /// - API customers (remote_id NOT NULL) => 1
  /// - Local-only customers (remote_id NULL) => 0
  Future<void> normalizeIsSynced() async {
    if (_db == null) return;

    // Set NULLs → 1 (default safety)
    _db!.execute('UPDATE customers SET is_synced = 1 WHERE is_synced IS NULL;');

    // Ensure all API customers are marked synced
    _db!.execute(
        'UPDATE customers SET is_synced = 1 WHERE remote_id IS NOT NULL;');

    // Ensure local-only customers are unsynced
    _db!.execute(
        'UPDATE customers SET is_synced = 0 WHERE remote_id IS NULL;');

    print('✅ Normalized is_synced values for all customers.');
  }

  Future<void> insertCustomers(List<Map<String, dynamic>> customers) async {
    if (_db == null) throw Exception("DB not initialized");
    final now = DateTime.now().toIso8601String();

    _db!.execute('BEGIN TRANSACTION;');
    try {
      for (final customer in customers) {
        await upsertCustomer(customer, now);
      }
      _db!.execute('COMMIT;');
    } catch (e) {
      _db!.execute('ROLLBACK;');
      rethrow;
    }

    await normalizeIsSynced();
  }

  Future<void> syncCustomersFromServer(String apiUrl, String sessionId) async {
    try {
      final response = await http.get(
        Uri.parse(apiUrl),
        headers: {'Cookie': 'session_id=$sessionId'},
      );

      if (response.statusCode != 200) {
        throw HttpException(
            'Failed to fetch customers: ${response.statusCode}');
      }

      await syncCustomersApi(response.body);
      print("✅ Customer sync completed");
    } catch (e) {
      print("❌ Error syncing customers: $e");
      rethrow;
    }
  }

  Future<void> syncCustomersApi(String jsonData) async {
    final decoded = json.decode(jsonData);
    final List<dynamic>? result =
        decoded is Map ? decoded['result'] : decoded;

    if (result == null) {
      print('syncCustomersApi: No "result" key in JSON data');
      return;
    }

    final customersList = result.cast<Map<String, dynamic>>();
    final now = DateTime.now().toIso8601String();

    final localIds = _db!
        .select('SELECT remote_id FROM customers WHERE remote_id IS NOT NULL')
        .map((row) => row['remote_id'] as int)
        .toSet();

    final serverIds = <int>{};

    _db!.execute('BEGIN TRANSACTION;');
    try {
      for (final customer in customersList) {
        final remoteId = customer['id'];
        serverIds.add(remoteId);

        final existing = _db!.select(
          'SELECT * FROM customers WHERE remote_id = ?',
          [remoteId],
        );

        if (existing.isEmpty) {
        _db!.execute('''
            INSERT INTO customers (remote_id, name, email, phone, contact_address, company_type, is_synced, synced_at)
            VALUES (?, ?, ?, ?, ?, ?, 1, ?);
          ''', [
            remoteId,
            customer['name'],
            customer['email'] is String ? customer['email'] : null,
            customer['phone'],
            customer['contact_address'],
            customer['company_type'],
            now,
          ]);
        } else {
          final row = existing.first;
          if (row['name'] != customer['name'] ||
              row['email'] != customer['email'] ||
              row['phone'] != customer['phone'] ||
              row['contact_address'] != customer['contact_address'] ||
              row['company_type'] != customer['company_type']) {
            _db!.execute('''
              UPDATE customers
              SET name = ?, email = ?, phone = ?, contact_address = ?, company_type = ?, synced_at = ?, is_synced = 1
              WHERE remote_id = ?;
            ''', [
              customer['name'],
              customer['email'] is String ? customer['email'] : null,
              customer['phone'],
              customer['contact_address'],
              customer['company_type'],
              now,
              remoteId,
            ]);
          }
        }
      }

      final idsToDelete = localIds.difference(serverIds);
      for (final id in idsToDelete) {
        _db!.execute('DELETE FROM customers WHERE remote_id = ?', [id]);
      }

      _db!.execute('COMMIT;');
    } catch (e) {
      _db!.execute('ROLLBACK;');
      rethrow;
    }

    await normalizeIsSynced();
  }

  Future<void> deleteUnsyncedCustomers() async {
    if (_db == null) {
      throw Exception("Database is not initialized.");
    }
    _db!.execute('DELETE FROM customers WHERE is_synced = 0;');
    print('✅ All unsynced local customer data cleared.');
  }

  /// Insert or update customer by remote_id or phone
  Future<void> upsertCustomer(
      Map<String, dynamic> customer, String now) async {
    final remoteId = customer['id'];
    final phone = customer['phone'];

    if (remoteId != null) {
      final stmt = _db!.prepare('SELECT id FROM customers WHERE remote_id = ?;');
      final result = stmt.select([remoteId]);
      stmt.dispose();

      if (result.isNotEmpty) {
        final rowId = result.first['id'];
        final updateStmt = _db!.prepare('''
          UPDATE customers SET
            name = ?, phone = ?, email = ?, contact_address = ?, company_type = ?, is_synced = 1, synced_at = ?
          WHERE id = ?;
        ''');
        updateStmt.execute([
          customer['name'],
          phone,
          customer['email'] is String ? customer['email'] : null,
          customer['contact_address'],
          customer['company_type'],
          now,
          rowId,
        ]);
        updateStmt.dispose();
        return;
      }
    }

    if (phone != null) {
      final stmt = _db!.prepare('SELECT id FROM customers WHERE phone = ?;');
      final result = stmt.select([phone]);
      stmt.dispose();

      if (result.isNotEmpty) {
        final rowId = result.first['id'];
        final updateStmt = _db!.prepare('''
          UPDATE customers SET remote_id = ?, name = ?, phone = ?, email = ?, contact_address = ?, company_type = ?, is_synced = 1, synced_at = ?
          WHERE id = ?;
        ''');
        updateStmt.execute([
          remoteId,
          customer['name'],
          phone,
          customer['email'] is String ? customer['email'] : null,
          customer['contact_address'],
          customer['company_type'],
          now,
          rowId,
        ]);
        updateStmt.dispose();
        return;
      }
    }

    final insertStmt = _db!.prepare('''
      INSERT INTO customers (remote_id, name, email, phone, contact_address, company_type, is_synced, synced_at)
      VALUES (?, ?, ?, ?, ?, ?, 1, ?);
    ''');
    insertStmt.execute([
      remoteId,
      customer['name'],
      customer['email'] is String ? customer['email'] : null,
      phone,
      customer['contact_address'],
      customer['company_type'],
      now,
    ]);
    insertStmt.dispose();
  }

  /// Insert new unsynced local customer
  Future<int> insertLocalCustomer(Map<String, dynamic> data) async {
    if (_db == null) throw Exception("DB not initialized");
    final now = DateTime.now().toIso8601String();
    final stmt = _db!.prepare('''
      INSERT INTO customers 
        (name, phone, email, contact_address, company_type, is_synced, synced_at)
      VALUES (?, ?, ?, ?, ?, 0, ?);
    ''');
    stmt.execute([
      data['name'],
      data['phone'],
      data['email'],
      data['contact_address'],
      data['company_type'],
      now,
    ]);
    stmt.dispose();

    final result = _db!.select('SELECT last_insert_rowid() AS id;');
    await normalizeIsSynced();
    return result.first['id'] as int;
  }

  List<Map<String, dynamic>> fetchCustomers() {
    if (_db == null) throw Exception("DB not initialized");
    final result = _db!.select('SELECT * FROM customers;');
    return result.map((row) => {
          'id': row['id'],
          'remote_id': row['remote_id'],
          'name': row['name'],
          'email': row['email'],
          'phone': row['phone'],
          'contact_address': row['contact_address'],
          'company_type': row['company_type'],
          'is_synced': row['is_synced'],
          'synced_at': row['synced_at'],
        }).toList();
  }

  List<Map<String, dynamic>> fetchUnsyncedCustomers() {
    if (_db == null) throw Exception("DB not initialized");
    final result =
        _db!.select('SELECT * FROM customers WHERE is_synced = 0;');
    return result.map((row) => {
          'id': row['id'],
          'name': row['name'],
          'email': row['email'],
          'phone': row['phone'],
          'contact_address': row['contact_address'],
          'company_type': row['company_type'],
        }).toList();
  }

  Future<void> markCustomerAsSynced(int localId, int? remoteId) async {
    if (_db == null) throw Exception("DB not initialized");
    final now = DateTime.now().toIso8601String();
    final stmt = _db!.prepare('''
      UPDATE customers SET is_synced = 1, remote_id = ?, synced_at = ?
      WHERE id = ?;
    ''');
    stmt.execute([remoteId, now, localId]);
    stmt.dispose();
    await normalizeIsSynced();
  }

  Future<void> updateLocalCustomer(
      int id, Map<String, dynamic> data) async {
    if (_db == null) throw Exception("DB not initialized");
    final now = DateTime.now().toIso8601String();
    final stmt = _db!.prepare('''
      UPDATE customers SET 
        name = ?, phone = ?, email = ?, contact_address = ?, company_type = ?, is_synced = 0, synced_at = ?
      WHERE id = ?;
    ''');
    stmt.execute([
      data['name'],
      data['phone'],
      data['email'],
      data['contact_address'],
      data['company_type'],
      now,
      id,
    ]);
    stmt.dispose();
    await normalizeIsSynced();
  }

  void debugPrintAllCustomers() {
    if (_db == null) {
      print('DB not initialized');
      return;
    }
    final result = _db!.select('SELECT * FROM customers;');
    if (result.isEmpty) {
      print('❌ No customer data in database.');
      return;
    }

    print('📦 SQLite Customers Table:');
    print('| ID | RemoteID | Name | Email | Phone | Address | Type | Synced |');
    print('|----|----------|------|-------|-------|---------|------|--------|');
    for (final row in result) {
      print(
          '| ${row['id']} | ${row['remote_id']} | ${row['name']} | ${row['email']} | ${row['phone']} | ${row['contact_address']} | ${row['company_type']} | ${row['is_synced']} |');
    }
  }

  void close() {
    _db?.dispose();
    _db = null;
    _dbPath = null;
  }

  Future<List<Customer>> getAllCustomers() async {
    if (_db == null) throw Exception("DB not initialized");
    final result = _db!.select('SELECT * FROM customers;');
    return result.map((row) => Customer.fromMap(row)).toList();
  }

  Future<void> clearCustomersTable() async {
    _db?.execute('DELETE FROM customers;');
    print('All customer data cleared from table.');
  }

  Future<bool> isPhoneExists(String phone, {int? excludeId}) async {
    if (_db == null) throw Exception("DB not initialized");
    final stmt = _db!.prepare('SELECT id FROM customers WHERE phone = ?');
    final result = stmt.select([phone]);
    stmt.dispose();

    if (result.isEmpty) return false;
    if (excludeId != null && result.first['id'] == excludeId) return false;
    return true;
  }
}
