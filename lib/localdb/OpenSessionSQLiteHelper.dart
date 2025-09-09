import 'dart:async';
import 'package:sqlite3/sqlite3.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class OpenSessionSQLiteHelper {
  static final OpenSessionSQLiteHelper instance = OpenSessionSQLiteHelper._internal();
  factory OpenSessionSQLiteHelper() => instance;
  OpenSessionSQLiteHelper._internal();

  Database? _db;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized && _db != null) return;
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'open_sessions.db');
    _db = sqlite3.open(path);

    _db!.execute('''
      CREATE TABLE IF NOT EXISTS open_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        pos_id INTEGER NOT NULL,
        session_id TEXT NOT NULL UNIQUE,
        opened_at TEXT NOT NULL,
        opening_cash REAL NOT NULL,
        notes TEXT,
        session_state INTEGER NOT NULL DEFAULT 1, -- 1 = open, 0 = closed
        synced INTEGER NOT NULL DEFAULT 0        -- 0 = not synced, 1 = synced
      );
    ''');

    _initialized = true;
  }

  Future<void> insertOpenSession({
    required int posId,
    required String sessionId,
    required double openingCash,
    String notes = '',
    String? openedAt, // Optional: store opening datetime, defaults to now
    int sessionState = 1,
    int synced = 0,
  }) async {
    await init();
    final openTime = openedAt ?? DateTime.now().toIso8601String();
    _db!.execute('''
      INSERT INTO open_sessions (pos_id, session_id, opened_at, opening_cash, notes, session_state, synced)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(session_id) DO UPDATE SET
        opened_at=excluded.opened_at,
        opening_cash=excluded.opening_cash,
        notes=excluded.notes,
        session_state=excluded.session_state,
        synced=excluded.synced;
    ''', [posId, sessionId, openTime, openingCash, notes, sessionState, synced]);
  }

  Future<Map<String, dynamic>?> getOpenSessionById(int posId) async {
    await init();
    final result = _db!.select('''
      SELECT * FROM open_sessions WHERE pos_id = ? AND session_state = 1 ORDER BY opened_at DESC LIMIT 1;
    ''', [posId]);

    if (result.isNotEmpty) {
      final row = result.first;
      return {
        'id': row['id'],
        'pos_id': row['pos_id'],
        'session_id': row['session_id'],
        'opened_at': row['opened_at'],
        'opening_cash': row['opening_cash'],
        'notes': row['notes'],
        'session_state': row['session_state'],
        'synced': row['synced'],
      };
    }
    return null;
  }

  Future<void> updateSessionState(int posId, int newState) async {
    await init();
    _db!.execute('''
      UPDATE open_sessions SET session_state = ? WHERE pos_id = ? AND session_state = 1;
    ''', [newState, posId]);
  }

  void close() {
    _db?.dispose();
    _db = null;
    _initialized = false;
  }
}
