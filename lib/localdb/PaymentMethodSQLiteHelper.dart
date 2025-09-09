import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

class PaymentMethodSQLiteHelper {
  static final PaymentMethodSQLiteHelper instance = PaymentMethodSQLiteHelper._privateConstructor();
  static Database? _db;
  String? _dbPath;

String? get dbpath => _dbPath;

  PaymentMethodSQLiteHelper._privateConstructor();

  Future<void> init() async {
    if (_db != null) return;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'appdata.db');
    _dbPath = path;
    _db = sqlite3.open(path);

    _db!.execute('''
      CREATE TABLE IF NOT EXISTS payment_methods (
        id INTEGER PRIMARY KEY,
        name TEXT,
        journal_id INTEGER,
        company_id INTEGER,
        config_ids TEXT
      );
    ''');
  }

  Future<void> upsertPaymentMethods(List<Map<String, dynamic>> methods) async {
    if (_db == null) throw Exception("DB not initialized");
    _db!.execute('BEGIN TRANSACTION;');
    try {
      for (final method in methods) {
        final exists = _db!.select('SELECT id FROM payment_methods WHERE id = ?', [method['id']]);
        if (exists.isNotEmpty) {
          _db!.execute(
            'UPDATE payment_methods SET name=?, journal_id=?, company_id=?, config_ids=? WHERE id=?',
            [
              method['name'],
              method['journal_id'] is int ? method['journal_id'] : null,
              method['company_id'],
              jsonEncode(method['config_ids']),
              method['id']
            ],
          );
        } else {
          _db!.execute(
            'INSERT INTO payment_methods (id, name, journal_id, company_id, config_ids) VALUES (?, ?, ?, ?, ?)',
            [
              method['id'],
              method['name'],
              method['journal_id'] is int ? method['journal_id'] : null,
              method['company_id'],
              jsonEncode(method['config_ids']),
            ],
          );
        }
      }
      _db!.execute('COMMIT;');
    } catch (e) {
      _db!.execute('ROLLBACK;');
      rethrow;
    }
  }

  List<Map<String, dynamic>> fetchPaymentMethodsForConfig(int posConfigId) {
    if (_db == null) throw Exception("DB not initialized");
    final result = _db!.select('SELECT * FROM payment_methods;');
    return result.where((row) {
      final configIds = List<int>.from(jsonDecode(row['config_ids']));
      return configIds.contains(posConfigId);
    }).map((row) => {
      'id': row['id'],
      'name': row['name'],
      'journal_id': row['journal_id'],
      'company_id': row['company_id'],
      'config_ids': jsonDecode(row['config_ids'])
    }).toList();
  }
}
