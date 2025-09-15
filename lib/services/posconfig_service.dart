import 'dart:convert';
import 'dart:io';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:rcspos/localdb/posconfigsqlitehelper.dart';
import 'package:rcspos/utils/urls.dart';

class POSConfigService {
  final _sqlite = posConfigSQLiteHelper.instance;
  final String apiUrl =
      '$baseurl/api/pos.config/?query={id,name,shop_addrs,shop_gst_no,shop_phone_no,shop_code,shop_admin_ids{id,name},last_session_closing_date}';

  /// 🔄 Fetch POS configs from API and store in SQLite. Falls back to offline data if API fails.
  Future<List<Map<String, dynamic>>> fetchPOSConfigs() async {
    final box = await Hive.openBox('login');
    final rawSession = box.get('session_id');

    if (rawSession == null || rawSession.toString().trim().isEmpty) {
      throw Exception('Session ID not found. Please login again.');
    }

    final sessionId = rawSession.toString().startsWith('session_id=')
        ? rawSession.toString()
        : 'session_id=$rawSession';

    try {
      final response = await http.get(
        Uri.parse(apiUrl),
        headers: {
          HttpHeaders.cookieHeader: sessionId,
          HttpHeaders.contentTypeHeader: 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List configsRaw = data['result'] ?? [];

        if (configsRaw.isEmpty) throw Exception('No configs found.');

        final parsed = configsRaw.map((e) => Map<String, dynamic>.from(e)).toList();
        await _sqlite.insertConfigs(parsed);
        return await _sqlite.getAllConfigs();
      } else {
        // Fallback to offline data
        final offline = await _sqlite.getAllConfigs();
        if (offline.isEmpty) {
          throw Exception(
              'API error ${response.statusCode}: No offline data available.');
        }
        return offline;
      }
    } catch (_) {
      final offline = await _sqlite.getAllConfigs();
      if (offline.isEmpty) rethrow;
      return offline;
    }
  }
 Future<int?> getShopId() async {
  final configs = await _sqlite.getAllConfigs();
  if (configs.isEmpty) return null;

  // Use only the numeric `id` for shopId
  final id = configs.first['id'];
  if (id is int) {
    return id;
  }

  // If for some reason `id` is stored as a string, parse it
  if (id is String) {
    return int.tryParse(id);
  }

  return null;
}
// Future<String> getShopOwnerName() async {
//   final configs = await _sqlite.getAllConfigs();
//   if (configs.isEmpty) return 'Unknown';

//   final dynamic adminRaw = configs.first['shop_admin_ids'];
//   List<dynamic> adminList = [];

//   // Handle cases: stored as JSON string or as a native list
//   if (adminRaw != null) {
//     if (adminRaw is String) {
//       try {
//         adminList = jsonDecode(adminRaw) as List<dynamic>;
//       } catch (_) {
//         adminList = [];
//       }
//     } else if (adminRaw is List) {
//       adminList = adminRaw;
//     }
//   }

//   if (adminList.isEmpty) return 'Unknown';

//   // Extract names safely
//   final names = adminList
//       .whereType<Map>()
//       .map((admin) => admin['name']?.toString())
//       .where((name) => name != null && name.trim().isNotEmpty)
//       .cast<String>()
//       .toList();

//   return names.isNotEmpty ? names.join(', ') : 'Unknown';
// }


Future<String> getShopAddress() async {
  final configs = await _sqlite.getAllConfigs();
  if (configs.isEmpty) return 'Unknown Address';

  final address = configs.first['shop_addrs'];
  if (address == null || address.toString().trim().isEmpty) {
    return 'Unknown Address';
  }
  return address.toString();
}

Future<String> getShopOwnerName() async {
  final configs = await _sqlite.getAllConfigs();
  if (configs.isEmpty) return 'Unknown Owner';

  final dynamic adminRaw = configs.first['shop_admin_ids'];
  List<dynamic> adminList = [];

  if (adminRaw != null) {
    if (adminRaw is String) {
      try {
        adminList = jsonDecode(adminRaw) as List<dynamic>;
      } catch (_) {
        adminList = [];
      }
    } else if (adminRaw is List) {
      adminList = adminRaw;
    }
  }

  if (adminList.isEmpty) return 'Unknown Owner';

  final names = adminList
      .whereType<Map>()
      .map((admin) => admin['name']?.toString())
      .where((name) => name != null && name.trim().isNotEmpty)
      .cast<String>()
      .toList();

  return names.isNotEmpty ? names.join(', ') : 'Unknown Owner';
}



  /// ⏳ Sync mechanism (e.g., called periodically)
  Future<void> syncPOSConfigs() async {
    final configs = await fetchPOSConfigs();
    // Add additional sync logic if needed (e.g., sending unsynced local changes)
    return;
  }
}
