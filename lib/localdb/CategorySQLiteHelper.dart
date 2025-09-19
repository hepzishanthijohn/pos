import 'package:sqlite3/sqlite3.dart';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class CategorySQLiteHelper {
  static final CategorySQLiteHelper _instance = CategorySQLiteHelper._internal();
  factory CategorySQLiteHelper() => _instance;
  CategorySQLiteHelper._internal();

  Database? _db;
  bool _isInitialized = false;

  /// Initialize the SQLite database.
  Future<void> init() async {
    if (_isInitialized) return;

    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'categories.db');
    print('CategorySQLiteHelper DB path: $path');



    _db = sqlite3.open(path);

    // Create table with correct schema matching server data
    _db!.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id INTEGER PRIMARY KEY,
        name TEXT,
        display_name TEXT,
        synced_at TEXT
      );
    ''');

    _isInitialized = true;
  }

  /// Insert or update categories using batch transaction.
  Future<void> insertOrUpdateCategories(List<Map<String, dynamic>> categories) async {
    if (!_isInitialized || _db == null) return;

    final db = _db!;
    db.execute('BEGIN TRANSACTION;');
    try {
      final insertStmt = db.prepare('''
        INSERT INTO categories (
          id, name, display_name, synced_at
        ) VALUES (?, ?, ?, datetime('now'))
        ON CONFLICT(id) DO UPDATE SET
          name = excluded.name,
          display_name = excluded.display_name,
          synced_at = datetime('now');
      ''');

      for (final cat in categories) {
        try {
          insertStmt.execute([
            cat['id'],
            cat['name'],
            cat['display_name'],
          ]);
        } catch (e) {
          print('Error inserting category ${cat['id']}: $e');
        }
      }
      insertStmt.dispose();
      db.execute('COMMIT;');
    } catch (e) {
      db.execute('ROLLBACK;');
      print('Failed upserting categories: $e');
    }
  }

  /// Delete categories not present in given list of IDs.
  Future<void> deleteCategoriesNotIn(List<int> ids) async {
    if (!_isInitialized || _db == null) return;

    final db = _db!;
    if (ids.isEmpty) {
      db.execute('DELETE FROM categories;');
    } else {
      final idsStr = ids.join(',');
      db.execute('DELETE FROM categories WHERE id NOT IN ($idsStr);');
    }
  }

  /// Fetch all categories ordered by display name.
  Future<List<Map<String, dynamic>>> fetchCategories() async {
    if (!_isInitialized || _db == null) return [];

    try {
      final result = _db!.select('SELECT * FROM categories ORDER BY display_name;');

      return result.map((row) {
        return {
          'id': row['id'],
          'name': row['name'],
          'display_name': row['display_name'],
        };
      }).toList();
    } catch (e) {
      print('Failed fetching categories: $e');
      return [];
    }
  }

  /// Return the full path to the database file.
  Future<String> getDatabasePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, 'categories.db');
  }

  /// Close the database connection.
  void close() {
    if (_db != null && _isInitialized) {
      _db!.dispose();
      _db = null;
      _isInitialized = false;
    }
  }
}
